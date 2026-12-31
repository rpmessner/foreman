defmodule Foreman.Runs do
  @moduledoc "Single-writer, file-backed snapshots of the records returned by `Foreman.Connect`."

  alias Foreman.Connect.{MergeGate, QuietAgent, Wire}

  @doc "Opens or creates a folder, returning records and named read problems. No handle stays open."
  def open(folder) do
    with {:ok, records, problems, _ended} <- resumable(folder), do: {:ok, records, problems}
  end

  @doc false
  def resumable(folder) do
    with :ok <- File.mkdir_p(folder), do: scan(folder, false)
  end

  @doc "Reads saved runs, including locally ended runs, without creating a folder."
  def saved(folder) do
    case scan(folder, true) do
      {:error, :enoent} -> {:ok, %{}, [], MapSet.new()}
      result -> result
    end
  end

  defp scan(folder, include_ended?) do
    with {:ok, names} <- File.ls(folder) do
      schemas = Wire.build()

      ended =
        for marker <- names, String.ends_with?(marker, ".json.ended"), into: MapSet.new() do
          Path.rootname(marker, ".ended")
        end

      {records, problems} =
        names
        |> Enum.filter(fn file ->
          String.ends_with?(file, ".json") and (include_ended? or file not in ended)
        end)
        |> Enum.sort()
        |> Enum.reduce({%{}, []}, fn name, {records, problems} ->
          case read(folder, name, schemas) do
            {:ok, record} -> {Map.put(records, record["run"], record), problems}
            {:error, reason} -> {records, [%{file: name, reason: reason} | problems]}
          end
        end)

      {:ok, records, Enum.reverse(problems), ended}
    end
  end

  @doc false
  def mark_ended(folder, file, reason) do
    if file == Path.basename(file) and String.ends_with?(file, ".json") do
      write(folder, file <> ".ended", %{"reason" => reason})
    else
      {:error, :invalid_filename}
    end
  end

  @doc "Replaces a run's snapshot. An error means the caller must not acknowledge the change."
  def put(folder, record) do
    if valid_record?(record, Wire.build()) do
      write(folder, filename(record["run"]), record)
    else
      {:error, :invalid_record}
    end
  end

  defp write(folder, file, data) do
    temporary =
      Path.join(
        folder,
        ".#{Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)}.tmp"
      )

    atomic_write(temporary, Path.join(folder, file), JSON.encode!(data))
  end

  defp atomic_write(temporary, destination, bytes) do
    written =
      File.open(temporary, [:write, :exclusive, :binary, :raw], fn file ->
        with :ok <- File.chmod(temporary, 0o600),
             :ok <- :file.write(file, bytes) do
          :file.sync(file)
        end
      end)

    case written do
      {:ok, :ok} ->
        case File.rename(temporary, destination) do
          :ok -> :ok
          {:error, _} = error -> discard(temporary, error)
        end

      {:ok, {:error, _} = error} ->
        discard(temporary, error)

      {:error, _} = error ->
        error
    end
  end

  defp discard(temporary, error) do
    File.rm(temporary)
    error
  end

  defp read(folder, name, schemas) do
    path = Path.join(folder, name)

    with {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, bytes} <- File.read(path),
         true <- String.valid?(bytes),
         {:ok, record} <- JSON.decode(bytes),
         true <- valid_record?(record, schemas),
         true <- filename(record["run"]) == name do
      {:ok, record}
    else
      {:ok, %File.Stat{}} -> {:error, :not_a_regular_file}
      {:error, reason} when is_atom(reason) -> {:error, reason}
      _ -> {:error, :invalid_record}
    end
  end

  # Run IDs come from the wire, not from the filesystem's filename alphabet.
  @doc false
  def filename(run), do: Base.encode16(:crypto.hash(:sha256, run), case: :lower) <> ".json"

  # Leave 17 bytes for the dash and run nonce in Git's ref path component.
  @doc false
  def valid_ticket_id?(ticket) do
    is_binary(ticket) and byte_size(ticket) <= 238 and
      Regex.match?(~r/\A[a-z][a-z0-9_]*-[a-z0-9]+(?:\.[1-9][0-9]*)*\z/, ticket)
  end

  @doc false
  def launch_names(ticket, nonce),
    do: {"#{String.slice(ticket, 0, 15)}-#{nonce}", "feat/#{ticket}-#{nonce}"}

  @doc false
  def base_branch(workspace), do: Map.get(workspace, "base_branch", "main")

  @doc false
  def valid_base_branch?(branch) when is_binary(branch) do
    String.valid?(branch) and branch not in ["", "@", "HEAD"] and
      not String.starts_with?(branch, "-") and not String.ends_with?(branch, ".") and
      not Regex.match?(~r/[\x00-\x20\x7f~^:?*\[\\]|\.\.|@\{/, branch) and
      Enum.all?(String.split(branch, "/"), fn part ->
        part != "" and not String.starts_with?(part, ".") and not String.ends_with?(part, ".lock")
      end)
  end

  def valid_base_branch?(_), do: false

  @doc false
  def valid_workspace?(
        %{
          "terminals" => terminals,
          "worktree" => worktree,
          "base_commit" => base,
          "branch" => branch
        } = workspace
      )
      when map_size(workspace) == 4 and is_binary(worktree) and is_binary(base) and
             is_binary(branch) do
    strings?(terminals) and Enum.all?(terminals, &(&1 != "")) and
      Enum.uniq(terminals) == terminals and String.valid?(worktree) and
      Path.type(worktree) == :absolute and
      Regex.match?(~r/\A(?:[0-9a-f]{40}|[0-9a-f]{64})\z/, base) and
      String.valid?(branch) and branch != "" and not String.starts_with?(branch, "-") and
      not String.contains?(branch, <<0>>) and not String.contains?(worktree, <<0>>)
  end

  def valid_workspace?(%{"base_branch" => base} = workspace),
    do: valid_base_branch?(base) and valid_workspace?(Map.delete(workspace, "base_branch"))

  def valid_workspace?(_), do: false

  defp valid_record?(%{"merge" => gate} = record, schemas),
    do:
      is_map(gate) and valid_record?(Map.delete(record, "merge"), schemas) and
        MergeGate.valid?(record)

  defp valid_record?(%{"merge_approval" => approval, "execution" => _} = record, schemas),
    do:
      MergeGate.valid_approval?(approval) and
        valid_record?(Map.delete(record, "merge_approval"), schemas)

  defp valid_record?(
         %{"execution" => execution, "workspace" => %{"terminals" => terminals}} = record,
         schemas
       ) do
    valid_execution?(execution, terminals, record) and
      valid_record?(Map.delete(record, "execution"), schemas)
  end

  defp valid_record?(%{"claim" => id, "workspace" => _} = record, schemas) when is_binary(id),
    do: String.valid?(id) and valid_record?(Map.delete(record, "claim"), schemas)

  defp valid_record?(%{"launch" => launch} = record, schemas),
    do:
      not Map.has_key?(record, "workspace") and valid_launch?(launch, record["ticket"]) and
        valid_record?(Map.delete(record, "launch"), schemas)

  defp valid_record?(%{"workspace" => workspace} = record, schemas),
    do: valid_workspace?(workspace) and valid_record?(Map.delete(record, "workspace"), schemas)

  defp valid_record?(
         %{
           "run" => run,
           "ticket" => ticket,
           "stage" => stage,
           "status" => status,
           "asks" => asks,
           "handled" => handled,
           "outbox" => outbox,
           "last_outcome" => outcome,
           "refusals" => refusals
         } = record,
         schemas
       )
       when map_size(record) == 9 and is_binary(run) and is_binary(ticket) do
    String.valid?(run) and String.valid?(ticket) and strings?(stage) and strings?(handled) and
      status in ~w(offered working waiting stopping finished) and valid_asks?(status, asks) and
      valid_outbox?(outbox, run, schemas) and valid_outcome?(outcome) and
      valid_refusals?(refusals)
  end

  defp valid_record?(_record, _schemas), do: false

  defp valid_launch?(%{"terminal_requested" => true} = launch, ticket),
    do: valid_launch?(Map.delete(launch, "terminal_requested"), ticket)

  defp valid_launch?(
         %{"checkout" => checkout, "name" => name, "workspace" => workspace} = launch,
         ticket
       )
       when map_size(launch) == 3 and is_binary(checkout) and is_binary(name) do
    String.valid?(checkout) and Path.type(checkout) == :absolute and
      not String.contains?(checkout, <<0>>) and
      valid_workspace?(workspace) and workspace["terminals"] == [] and
      valid_launch_names?(name, workspace, ticket) and
      workspace["worktree"] == Path.join(checkout <> "-worktrees", name)
  end

  defp valid_launch?(_, _), do: false

  defp valid_launch_names?(name, %{"base_branch" => _, "branch" => branch}, ticket) do
    with true <- valid_ticket_id?(ticket),
         [_, nonce] <- Regex.run(~r/-([0-9a-f]{16})\z/, name) do
      launch_names(ticket, nonce) == {name, branch}
    else
      _ -> false
    end
  end

  defp valid_launch_names?(name, workspace, _ticket) do
    Regex.match?(~r/\A[a-z0-9-]{1,12}-[0-9a-f]{16}\z/, name) and
      workspace["branch"] == "feat/#{name}"
  end

  defp valid_execution?(
         %{"offer" => offer, "stack" => [_ | _] = stack, "notices" => notices} = execution,
         terminals,
         record
       ) do
    (is_nil(execution["sent_back_head"]) or strings?([execution["sent_back_head"]])) and
      valid_offer?(offer, record) and Enum.all?(stack, &valid_scope?/1) and
      valid_stack?(stack, Enum.reverse(terminals)) and is_list(notices) and
      Enum.all?(notices, &valid_notice?(&1, terminals)) and
      Enum.uniq_by(notices, & &1["id"]) == notices
  end

  defp valid_execution?(_execution, _terminals, _record), do: false

  defp valid_offer?(
         %{
           "run" => run,
           "ticket" => ticket,
           "title" => title,
           "body" => body,
           "project" => project,
           "checkout" => checkout
         },
         %{"run" => run, "ticket" => ticket}
       ) do
    strings?([title, body, project, checkout]) and Path.type(checkout) == :absolute and
      not String.contains?(checkout, <<0>>)
  end

  defp valid_offer?(_offer, _record), do: false

  defp valid_scope?(%{"path" => path, "worker" => worker, "state" => state} = scope) do
    strings?(path) and strings?([worker]) and
      (is_nil(scope["returned"]) or strings?(scope["returned"])) and
      QuietAgent.valid_attempt?(scope["quiet"]) and
      case {path, state, scope} do
        {[], "active", %{"terminal" => terminal}} ->
          terminal?(terminal)

        {[_ | _], state, %{"name" => name}} ->
          is_binary(name) and Regex.match?(~r/\Afm-child-[0-9a-f]{22}\z/, name) and
            valid_child?(state, scope)

        _ ->
          false
      end
  end

  defp valid_scope?(_scope), do: false

  defp valid_child?(state, scope) when state in ~w(pending launching),
    do: is_nil(scope["terminal"]) and (is_nil(scope["revision"]) or strings?([scope["revision"]]))

  defp valid_child?("active", scope) do
    terminal?(scope["terminal"]) and
      (is_nil(scope["lead_question"]) or strings?([scope["lead_question"]]))
  end

  defp valid_child?("retiring", %{
         "terminal" => terminal,
         "result" => %{"id" => id, "summary" => summary}
       }),
       do: terminal?(terminal) and strings?([id, summary])

  defp valid_child?(_state, _scope), do: false

  defp valid_stack?([top | parents], terminals) do
    Enum.all?(parents, &(&1["state"] == "active")) and
      List.last([top | parents])["path"] == [] and
      Enum.all?(Enum.zip([top | parents], parents), fn {child, parent} ->
        length(child["path"]) > length(parent["path"]) and
          List.starts_with?(child["path"], parent["path"])
      end) and
      Enum.flat_map([top | parents], fn scope ->
        if scope["terminal"], do: [scope["terminal"]], else: []
      end) == terminals
  end

  defp valid_notice?(
         %{"id" => id, "terminal" => terminal, "message" => message, "attempted" => attempted},
         terminals
       ),
       do: strings?([id, message]) and terminal in terminals and is_boolean(attempted)

  defp valid_notice?(_notice, _terminals), do: false

  defp terminal?(address), do: is_binary(address) and Regex.match?(~r/\At[a-z0-9]+\z/, address)

  defp strings?(list),
    do: is_list(list) and Enum.all?(list, &(is_binary(&1) and String.valid?(&1)))

  defp valid_asks?("waiting", asks) when is_map(asks) and map_size(asks) == 1 do
    [{id, ask}] = Map.to_list(asks)

    is_binary(id) and String.valid?(id) and
      case ask do
        %{"kind" => "merge", "commit" => pin} ->
          is_binary(pin) and String.valid?(pin)

        %{"kind" => kind, "commit" => nil} ->
          kind in ~w(question pictures) and
            (is_nil(ask["terminal"]) or terminal?(ask["terminal"]))

        _ ->
          false
      end
  end

  defp valid_asks?(status, asks), do: status != "waiting" and asks == %{}

  defp valid_outbox?(outbox, run, schemas) do
    is_list(outbox) and
      Enum.all?(outbox, fn
        %{"type" => type, "run" => ^run} = frame when type in ~w(progress ask finish) ->
          match?({:ok, _}, Wire.encode(frame, schemas))

        _ ->
          false
      end)
  end

  defp valid_refusals?(refusals) do
    is_list(refusals) and
      Enum.all?(refusals, fn
        %{"code" => code, "id" => id, "type" => type} ->
          code in ~w(unknown_run not_allowed out_of_date invalid) and is_binary(id) and
            String.valid?(id) and type in ~w(progress ask finish)

        _ ->
          false
      end)
  end

  defp valid_outcome?(nil), do: true

  defp valid_outcome?(%{"type" => "answer", "ask" => ask, "outcome" => outcome}) do
    is_binary(ask) and outcome in ~w(answered approved withdrawn out_of_date merged unanswered)
  end

  defp valid_outcome?(%{"type" => "finish", "outcome" => outcome}),
    do: outcome in ~w(merged done stopped failed)

  defp valid_outcome?(_), do: false
end
