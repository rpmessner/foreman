defmodule Foreman.Runner.Question do
  @moduledoc false

  alias Foreman.Runner.{AgentResult, Commands, Drive, Hold, Packet, Records, RepoFacts}

  @max_bytes 16_384
  @max_result 1_048_576
  @receipt_fields ["worker", "path", "outcome", "digest", "question_id"]
  @invalid {:agent_failed, "answerer result is invalid, changed, or for a different round"}
  @wrong_target {:agent_failed,
                 "build terminal is not the live terminal pinned for this question"}
  @wrong_question {:agent_failed,
                   "answerer did not name its verified text question on this ticket"}

  def observe(_opts, %{record: %{question: :invalid}}),
    do: {:agent_failed, %{reason: "invalid answerer round in loop.md"}}

  def observe(_opts, %{record: %{question: %{relay: {:ambiguous, _}, id: id}}}),
    do: {:result_unknown, %{reason: unknown(id)}}

  def observe(opts, %{record: %{question: %{relay: :unsent} = question}} = ctx) do
    case verified_result(opts, ctx, question) do
      {:ok, result} when is_nil(question.result) ->
        remember_result(opts, ctx, result)

      {:ok, result} ->
        case answer(opts, ctx, result) do
          {:ok, event, text} ->
            {event, %{return_to: ctx.record.return_to, validated: result, text: text}}

          :waiting ->
            nil

          {:error, fault} ->
            fault_event(fault)
        end

      :waiting ->
        nil

      {:error, fault} ->
        fault_event(fault)
    end
  end

  def observe(_opts, _ctx), do: {:agent_failed, %{reason: "missing answerer handoff in loop.md"}}

  defp remember_result(opts, ctx, result) do
    with :ok <- confirm_owner(opts, ctx, result),
         :ok <- clear(opts, ctx),
         :ok <- unchanged(result),
         true <- Records.current?(ctx.repo, ctx.ticket, ctx.record) do
      if append(opts, ctx, "result", result.fields) == :ok and
           appended?(ctx, "result", result.fields) do
        nil
      else
        fault_event(
          {:agent_failed, "skills loop_record.py did not confirm the answerer result receipt"}
        )
      end
    else
      {:error, :relay_deferred} -> nil
      false -> nil
      {:error, fault} -> fault_event(fault)
    end
  end

  defp verified_result(opts, ctx, %{agent: agent, result: nil}) do
    case AgentResult.read(opts, ctx, "answerer", &(&1 == agent)) do
      {:result, %{path: path, text: bytes}} -> verify(opts, ctx, path, bytes)
      {:failure, event, reason} -> {:error, {event, reason}}
      :waiting -> :waiting
      :not_started -> {:error, @invalid}
    end
  end

  defp verified_result(opts, ctx, %{agent: %{"round" => round}, result: receipt}) do
    path = Packet.result(ctx, "answerer", round)

    with %{"path" => ^path} <- receipt,
         {:ok, bytes} <- result_bytes(path),
         {:ok, result} <- verify(opts, ctx, path, bytes),
         :ok <- matches_receipt(result, receipt) do
      {:ok, result}
    else
      {:error, _} = error -> error
      _ -> {:error, @invalid}
    end
  end

  defp verify(opts, ctx, path, bytes) do
    with {:ok, ^bytes} <- result_bytes(path),
         {:ok, %{stdout: stdout}} <-
           Commands.script(opts, ctx.repo, "validate_result.py", ["answerer", path], :read_only),
         {:ok, row} <- JSON.decode(stdout),
         {:ok, ^row} <- JSON.decode(bytes),
         {:ok, ^bytes} <- result_bytes(path),
         {:ok, typed} <- outcome(row) do
      digest = Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)
      fields = Map.merge(typed, %{"worker" => "answerer", "path" => path, "digest" => digest})
      {:ok, %{row: row, bytes: bytes, fields: fields}}
    else
      _ -> {:error, @invalid}
    end
  end

  defp outcome(%{"outcome" => "answered", "answer" => a, "citation" => c} = row)
       when map_size(row) == 3 and is_binary(a) and is_binary(c) do
    if nonblank?(a) and nonblank?(c), do: {:ok, %{"outcome" => "answered"}}
  end

  defp outcome(%{"outcome" => "owner", "question_id" => id} = row)
       when map_size(row) == 2 and is_binary(id),
       do: {:ok, %{"outcome" => "owner", "question_id" => id}}

  defp outcome(_row), do: :invalid

  defp confirm_owner(opts, ctx, %{row: %{"outcome" => "owner", "question_id" => id}}) do
    case owner_question(opts, ctx, id) do
      {:ok, _} -> :ok
      error -> error
    end
  end

  defp confirm_owner(_opts, _ctx, _result), do: :ok

  defp owner_question(opts, ctx, id) do
    address = ctx.record.question.agent["terminal"]

    with {:ok, "question", %{"kind" => "text", "asked_by" => %{"address" => ^address}} = ask} <-
           Hold.read_ask(opts, ctx, id),
         true <- ask["status"] in ["answered", "open", "needs_evidence", "set_aside"] do
      {:ok, ask}
    else
      _ -> {:error, @wrong_question}
    end
  end

  defp answer(_opts, _ctx, %{row: %{"outcome" => "answered"} = row}),
    do: {:ok, :answered, Map.take(row, ["answer", "citation"])}

  defp answer(opts, ctx, %{row: %{"outcome" => "owner", "question_id" => id}}) do
    case owner_question(opts, ctx, id) do
      {:ok, %{"status" => "answered", "answer" => %{"write" => text}}} when is_binary(text) ->
        if nonblank?(text),
          do: {:ok, :owner_answered, %{"answer" => text, "question_id" => id}},
          else: {:error, @wrong_question}

      {:ok, %{"status" => "answered"}} ->
        {:error, @wrong_question}

      {:ok, _} ->
        :waiting

      error ->
        error
    end
  end

  def relay(
        opts,
        %{
          from: :asked,
          record: %{question: %{id: id, relay: :unsent, result: receipt}},
          data: %{validated: result, text: body}
        } = ctx
      )
      when is_map(receipt) do
    message = "[Answer to #{ctx.ticket} question #{id}] " <> quote_data(body)

    with :ok <- matches_receipt(result, receipt),
         :ok <- unchanged(result),
         :ok <- message_size(message),
         {:ok, %{"address" => address} = pin} <- pinned_target(opts, ctx),
         :ok <- clear(opts, ctx),
         true <- Records.current?(ctx.repo, ctx.ticket, ctx.record) do
      fields = %{"relay_id" => id, "terminal" => address}

      with :ok <- append(opts, ctx, "relay_attempt", fields),
           {:ok, _, ^body} <- answer(opts, ctx, result),
           :ok <- clear(opts, ctx),
           {:ok, ^pin} <- pinned_target(opts, ctx),
           :ok <- unchanged(result),
           true <- appended?(ctx, "relay_attempt", fields),
           :ok <- Commands.send_answer(opts, ctx.repo, address, message),
           :ok <- append(opts, ctx, "relay_delivered", fields) do
        {:ok, []}
      else
        _ -> {:error, {:result_unknown, unknown(id)}}
      end
    else
      false -> {:error, :relay_deferred}
      error -> error
    end
  end

  def relay(_opts, _ctx), do: {:error, @invalid}

  defp quote_data(body) do
    # The PTY gets a single header and JSON value, never control bytes or pasted newlines.
    Regex.replace(~r/[<>\x7f-\x9f\x{2028}\x{2029}]/u, JSON.encode!(body), fn <<code::utf8>> ->
      "\\u" <> (code |> Integer.to_string(16) |> String.pad_leading(4, "0"))
    end)
  end

  defp message_size(message) when byte_size(message) <= @max_bytes, do: :ok
  defp message_size(_), do: {:error, {:agent_failed, "answer is too long to relay"}}

  defp append(opts, ctx, kind, fields) do
    case Commands.script(
           opts,
           ctx.repo,
           "loop_record.py",
           ["runner", ctx.ticket, kind, JSON.encode!(fields)],
           {:may_act, "record answerer #{kind} in #{Packet.loop(ctx)}"}
         ) do
      {:ok, %{stdout: stdout}} ->
        if String.trim(stdout) == "#{ctx.ticket}: runner #{kind}", do: :ok, else: :unconfirmed

      _ ->
        :unconfirmed
    end
  end

  defp appended?(ctx, kind, fields),
    do: Records.appended_runner?(ctx.repo, ctx.ticket, ctx.record, Map.put(fields, "kind", kind))

  defp nonblank?(text), do: String.valid?(text) and String.trim(text) != ""

  defp clear(opts, ctx) do
    if Drive.clear(opts, ctx) == :ok and
         RepoFacts.relay_instruction_clear?(opts, ctx.repo, ctx.ticket),
       do: :ok,
       else: {:error, :relay_deferred}
  end

  defp matches_receipt(result, receipt) do
    if result.fields == Map.take(receipt, @receipt_fields),
      do: :ok,
      else: {:error, @invalid}
  end

  defp unchanged(%{fields: %{"path" => path}, bytes: bytes}) do
    if result_bytes(path) == {:ok, bytes}, do: :ok, else: {:error, @invalid}
  end

  defp result_bytes(path) do
    if directory?(Path.dirname(path)), do: read(path, @max_result), else: :error
  end

  defp unknown(id),
    do: "answer relay #{id} result unknown; inspect the recorded attempt before recovery"

  defp fault_event({event, reason}), do: {event, %{reason: reason}}

  def target(opts, ctx) do
    address = ctx.record.fields["Terminal"]
    worktree = ctx.record.fields["Worktree"]
    ticket = ctx.ticket

    with true <- is_binary(address) and Regex.match?(~r/\At[0-9a-zA-Z]+\z/, address),
         "/" <> _ <- worktree,
         {:ok,
          %{
            "state" => "live",
            "address" => ^address,
            "cwd" => ^worktree,
            "labels" => %{"ticket" => ^ticket},
            "pid" => pid,
            "created_ms" => created
          } = terminal} <-
           Commands.terminal(opts, ctx.repo, address),
         true <- is_integer(pid) and pid > 0 and is_integer(created) and created > 0,
         false <-
           match?(%{"status" => %{"state" => state}} when state in ["blocked", "error"], terminal) do
      {:ok, Map.take(terminal, ["address", "cwd", "pid", "created_ms"])}
    else
      _ -> {:error, @wrong_target}
    end
  end

  defp pinned_target(opts, ctx) do
    round = ctx.record.question.agent["round"]
    path = Packet.packet_path(ctx, "answerer", round)

    ticket = ctx.ticket

    with true <- is_integer(round) and directory?(Path.dirname(path)),
         {:ok, bytes} <- read(path, @max_result),
         {:ok, %{stdout: stdout}} <-
           Commands.script(
             opts,
             ctx.repo,
             "validate_result.py",
             ["answerer-packet", path],
             :read_only
           ),
         {:ok, %{"ticket" => ^ticket, "round" => ^round, "relay_target" => pin} = packet} <-
           JSON.decode(stdout),
         {:ok, ^packet} <- JSON.decode(bytes),
         {:ok, ^bytes} <- read(path, @max_result),
         {:ok, ^pin} <- target(opts, ctx) do
      {:ok, pin}
    else
      _ -> {:error, @wrong_target}
    end
  end

  def route(paths, <<"[", _::binary>> = line) do
    case Regex.run(~r/\A\[([^\]\r\n]*) question\](.*)\z/s, line) do
      [_, id, body] ->
        ticket = if byte_size(id) <= @max_bytes and Records.ticket?(id), do: id

        case message_text(line, body, ticket) do
          {:ok, text} -> route_to_repo(paths, ticket, text)
          {:error, reason} -> {:ignored, ticket, reason}
        end

      nil ->
        nil
    end
  end

  def route(_paths, _line), do: nil

  defp message_text(line, _body, _ticket) when byte_size(line) > @max_bytes,
    do: {:error, "message is too long"}

  defp message_text(_line, _body, nil), do: {:error, "invalid ticket"}

  defp message_text(_line, " " <> text, _ticket) do
    if String.valid?(text) do
      text = text |> String.trim_trailing("\n") |> String.trim_trailing("\r")

      cond do
        String.trim(text) == "" -> {:error, "empty question"}
        String.contains?(text, ["\r", "\n", <<0>>]) -> {:error, "invalid question text"}
        true -> {:ok, text}
      end
    else
      {:error, "invalid question text"}
    end
  end

  defp message_text(_line, body, _ticket) when body in ["", "\n", "\r\n"],
    do: {:error, "empty question"}

  defp message_text(_line, _body, _ticket), do: {:error, "invalid question text"}

  defp route_to_repo(:unavailable, ticket, _text),
    do: {:ignored, ticket, "tracked repos could not be read"}

  defp route_to_repo(paths, ticket, text) do
    case Enum.filter(paths, &regular?(Path.join([&1, "builds", ticket, "loop.md"]))) do
      [repo] -> {:question, repo, ticket, text}
      [] -> {:ignored, ticket, "no tracked repo records this ticket"}
      _ -> {:ignored, ticket, "more than one tracked repo records this ticket"}
    end
  end

  def packet(opts, ctx) do
    fields = ctx.record.fields
    brief = Path.join(Packet.dir(ctx), Path.basename(fields["Brief"] || "brief.md"))
    ticket = Path.join([ctx.repo, "tickets", ctx.ticket <> ".md"])

    address = Foreman.Runner.Drive.terminal(opts)

    with true <- is_binary(address) and fields["Coordinator"] == address,
         true <- is_binary(fields["Terminal"]) and String.trim(fields["Terminal"]) != "",
         {:ok, brief_text} <- read(brief, 1_048_576),
         {:ok, ticket_text} <- read(ticket, 1_048_576) do
      specs = specs(opts, ctx.repo, brief_text <> "\n" <> ticket_text)
      {:ok, ctx.data.question, [brief, ticket | specs]}
    else
      _ ->
        {:error, {:question_unavailable, "cannot verify build route, brief or ticket"}}
    end
  end

  defp specs(opts, repo, records) do
    for [path] <- Regex.scan(~r{docs/specs/[a-zA-Z0-9_/-]+(?:\.[a-zA-Z0-9_-]+)*\.md\b}, records),
        not Enum.any?(Path.split(path), &(&1 in [".", ".."])),
        root <- [repo, Keyword.fetch!(opts, :skills_checkout)],
        file = Path.join(root, path),
        regular?(file),
        uniq: true,
        do: file
  end

  def read_text(text, worktree, ticket) do
    if String.starts_with?(text, "/") and String.ends_with?(text, "/question.md"),
      do: question_file(text, worktree, ticket),
      else: {:ok, text}
  end

  defp question_file(path, worktree, ticket) do
    with true <- is_binary(worktree) and Path.type(worktree) == :absolute,
         build = Path.join([worktree, "builds", ticket]),
         true <- Path.join(build, "question.md") == path,
         true <- Enum.all?([worktree, Path.dirname(build), build], &directory?/1) do
      case read(path, @max_bytes) do
        {:ok, _} = result -> result
        _ -> {:error, "question file is unreadable, invalid or too long"}
      end
    else
      _ -> {:error, "question file does not match the recorded worktree"}
    end
  end

  defp read(path, max_bytes) do
    with {:ok, %{type: :regular, size: size}} when size <= max_bytes <- File.lstat(path),
         {:ok, bytes} when byte_size(bytes) <= max_bytes <- File.read(path) do
      nonempty(bytes)
    else
      _ -> :error
    end
  end

  defp nonempty(text) do
    if String.valid?(text) and not String.contains?(text, <<0>>) and String.trim(text) != "",
      do: {:ok, text},
      else: :error
  end

  defp regular?(path), do: match?({:ok, %{type: :regular}}, File.lstat(path))
  defp directory?(path), do: match?({:ok, %{type: :directory}}, File.lstat(path))
end
