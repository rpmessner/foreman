defmodule Foreman.Runner.RepoFacts do
  @moduledoc false
  alias Foreman.BuildGuards
  alias Foreman.Runner.Commands

  @review_id ~r/\A[a-z0-9][a-z0-9_.-]*-q-[0-9a-f]{16}\z/

  # skills' factory-runner spec, decision 28.
  @agent_stages ~w(prepare design build review correct try-it)
  @no_agent_stages ~w(select publish merge-approval integrate close-out)

  # Match dispatch/instruct.py's note wire format, retaining the creation and
  # latest outcome positions separately. The pending projection omits both.

  def read(opts, path) do
    with {:ok, %{} = routes} <- Commands.docket(opts, path, ["coordinator", "--json"]),
         {:ok, route} <- route(routes[path]) do
      case house(opts, path) do
        {:ok, %{"x-house" => %{"runner" => "drive"}} = house} ->
          # Decision 28: a repo with a note the runner cannot hand to an agent does not drive.
          case notes_in(house) do
            {:ok, _} ->
              Map.merge(route, %{mode: :drive, watch_confirmed?: true})

            {:error, {:repo_notes, reason}} ->
              Map.merge(route, %{mode: :watch, watch_confirmed?: true, notes_refusal: reason})
          end

        {:ok, _} ->
          Map.merge(route, %{mode: :watch, watch_confirmed?: true})

        _ ->
          Map.merge(route, %{mode: :watch, watch_confirmed?: false})
      end
    else
      _ -> %{mode: :watch, parked: false, coordinator: true, watch_confirmed?: false}
    end
  end

  # docket's project-settings spec, decision 47: the runner cannot follow a project's
  # settings yet, so it starts no build where they differ from the template, or where
  # docket cannot say. Returns why, or nil when the runner may start builds.
  def settings_refusal(opts, repo) do
    case Commands.docket(opts, repo, ["settings", "show", "--json"]) do
      {:ok, %{"version" => 1, "unreadable" => nil, "settings" => rows, "custom_steps" => steps}}
      when is_list(rows) and rows != [] and is_list(steps) ->
        changed = for %{"changed" => true} = row <- rows, do: row["setting"]

        cond do
          not Enum.all?(
            rows,
            &match?(
              %{"setting" => name, "changed" => flag}
              when is_binary(name) and is_boolean(flag),
              &1
            )
          ) ->
            "docket cannot say whether the project's settings match its template"

          changed != [] ->
            "#{Enum.join(changed, ", ")} differs from the project's template"

          steps != [] ->
            "the project has custom steps"

          true ->
            nil
        end

      _ ->
        "docket cannot say whether the project's settings match its template"
    end
  end

  def queue(opts, path) do
    with {:ok, ready} when is_list(ready) <-
           Commands.docket(opts, path, ["ready", "--go", "--json"]),
         {:ok, %{} = capacity} <- Commands.docket(opts, path, ["capacity", "--json"]) do
      {ready, capacity}
    else
      _ -> {[], %{}}
    end
  end

  def needs_review(opts, repo) do
    case Commands.docket(opts, repo, ["repo", "review-routing", "--json"]) do
      {:ok, %{"needs_review" => required}} when is_boolean(required) -> required
      _ -> nil
    end
  end

  def watch_observations(opts, repo) do
    with {:ok, tickets} <- tickets(opts, repo) do
      {:ok, %{tickets: tickets, holds: %{}, questions: %{}}}
    end
  end

  def observations(opts, repo) do
    with {:ok, %{"pending_instructions" => pending} = go} when is_list(pending) <-
           Commands.go_state(opts, repo),
         {:ok, abandons} <- abandons(Map.get(go, "pending_abandons", [])),
         {:ok, %{} = holds} <- holds(opts, repo),
         {:ok, tickets} <- tickets(opts, repo),
         {:ok, questions} when is_list(questions) <-
           Commands.docket(opts, repo, ["question", "ls", "--json"]) do
      {:ok,
       %{
         instructions: instructions(pending),
         abandons: abandons,
         holds: holds,
         tickets: tickets,
         questions: Enum.group_by(Enum.filter(questions, &is_map/1), & &1["ticket"])
       }}
    else
      _ -> {:error, :repo_observations}
    end
  end

  def research_questions(opts, repo) do
    with {:ok, rows} when is_list(rows) <-
           Commands.docket(opts, repo, ["question", "ls", "--json"]),
         true <- Enum.all?(rows, &is_map/1) do
      {:ok, rows}
    else
      _ -> {:error, :questions_unavailable}
    end
  end

  def research_ticket?(ticket, record),
    do: BuildGuards.check(:research_ticket, %{ticket: ticket, ticket_record: record}, nil)

  def research_review_id?(id), do: is_binary(id) and Regex.match?(@review_id, id)

  def research_accept(opts, repo, ticket, questions) do
    with {:ok, id} <- research_decision(ticket, questions, "accept"),
         {:ok, %{"id" => ^ticket, "status" => "closed"} = shown} <-
           Commands.docket(opts, repo, ["show", ticket, "--json"]),
         true <- research_ticket?(ticket, shown) do
      {:ok, %{ticket: ticket, ticket_record: shown, research_review: id}}
    else
      _ -> :unverified
    end
  end

  def research_send_back(opts, repo, ticket, questions) do
    with {:ok, id} <- research_decision(ticket, questions, "send_back"),
         {:ok, %{"id" => ^ticket, "status" => status} = shown}
         when status in ["open", "in_progress"] <-
           Commands.docket(opts, repo, ["show", ticket, "--json"]),
         true <- research_ticket?(ticket, shown) do
      {:ok, %{ticket: ticket, ticket_record: shown, research_review: id}}
    else
      _ -> :unverified
    end
  end

  defp research_decision(ticket, questions, decision) when is_list(questions) do
    reviews = Enum.filter(questions, &match?(%{"kind" => "review", "ticket" => ^ticket}, &1))

    # Use the same persisted (created, id) order as dispatch, not answer time.
    with true <- Enum.all?(reviews, &known_settled_review?/1),
         %{
           "id" => id,
           "status" => "answered",
           "answer" => %{"review" => %{"decision" => ^decision}}
         } <- Enum.max_by(reviews, &{&1["created"], &1["id"]}, fn -> nil end),
         1 <- Enum.count(reviews, &(&1["id"] == id)) do
      {:ok, id}
    else
      _ -> :unverified
    end
  end

  defp research_decision(_ticket, _questions, _decision), do: :unverified

  def research_checkout(opts, repo) do
    with {:ok, %{"work_branch" => work, "default_branch" => default} = route}
         when is_binary(work) and is_binary(default) <-
           Commands.docket(opts, repo, ["branch", "--json"]) do
      case Map.get(route, "code_repo") do
        nil -> {:ok, repo}
        "/" <> _ = checkout -> {:ok, checkout}
        _ -> :unverified
      end
    else
      _ -> :unverified
    end
  end

  defp known_settled_review?(%{"id" => id, "created" => created, "status" => status})
       when is_binary(created) and status in ["answered", "withdrawn"] do
    research_review_id?(id) and match?({:ok, _, _}, DateTime.from_iso8601(created))
  end

  defp known_settled_review?(_), do: false

  def relay_instruction_clear?(opts, repo, ticket) do
    case Commands.go_state(opts, repo) do
      {:ok, %{"pending_instructions" => rows}} when is_list(rows) ->
        Enum.all?(rows, fn
          %{"ticket" => id} when is_binary(id) -> id != ticket
          _ -> false
        end)

      _ ->
        false
    end
  end

  def held?(opts, repo, ticket) do
    ticket_hold(opts, repo, ticket) != {:ok, nil}
  end

  def ticket_hold(opts, repo, ticket) do
    case holds(opts, repo) do
      {:ok, %{} = holds} -> {:ok, owner_hold(holds[ticket])}
      _ -> {:error, :holds_unavailable}
    end
  end

  def owner_hold(nil), do: nil
  def owner_hold(%{"hold" => %{} = hold}), do: owner_hold(hold)
  # Docket records a PR wait through the same store as owner holds. It is
  # not a repo/ticket veto: the pinned approval guard owns that wait.
  def owner_hold(%{"waits_on" => "https://github.com/" <> _}), do: nil
  def owner_hold(%{"reason" => reason} = hold) when is_binary(reason), do: hold
  def owner_hold(_), do: %{"reason" => "unrecognised docket hold"}

  # go-state.py lists docket's accepted abandonments for current builds. More than one
  # for a ticket is ambiguous, so neither is offered to the guard.
  defp abandons(rows) when is_list(rows) do
    if Enum.all?(rows, &match?(%{"ticket" => ticket} when is_binary(ticket), &1)) do
      {:ok,
       rows
       |> Enum.group_by(& &1["ticket"])
       |> Enum.flat_map(fn
         {ticket, [row]} -> [{ticket, row}]
         _ -> []
       end)
       |> Map.new()}
    else
      :error
    end
  end

  defp abandons(_), do: :error

  defp instructions(rows) when is_list(rows) do
    rows
    |> Enum.filter(fn
      %{"id" => id, "ticket" => ticket, "kind" => kind}
      when is_binary(id) and kind in ["stop", "resume", "ordinary"] ->
        Foreman.Runner.Records.ticket?(ticket) and Regex.match?(~r/\A[0-9a-f]{12}\z/, id)

      _ ->
        false
    end)
    |> Enum.group_by(& &1["ticket"])
  end

  defp instructions(_), do: %{}

  # The history of a ticket's instructions, as skills' `instruct.py status` reports it:
  # `first` is the note that created the instruction and `last` its latest note, both
  # indices into the same note order. The note format itself is skills' to change.
  def instruction_notes(opts, repo, ticket) when is_binary(ticket) do
    with {:ok, %{stdout: stdout}} <-
           Commands.script(opts, repo, "instruct.py", ["status", ticket, "--json"], :read_only),
         {:ok, rows} when is_list(rows) <- JSON.decode(stdout),
         {:ok, notes} <- instruction_rows(rows, ticket),
         true <- map_size(notes) == length(rows),
         true <- notes |> Map.values() |> Enum.uniq_by(& &1.first) |> length() == length(rows) do
      {:ok, notes}
    else
      _ -> {:error, :instruction_history_unavailable}
    end
  end

  def instruction_notes(_opts, _repo, _ticket), do: {:error, :instruction_history_unavailable}

  defp instruction_rows(rows, ticket) do
    Enum.reduce_while(rows, {:ok, %{}}, fn row, {:ok, notes} ->
      case instruction_row(row, ticket) do
        %{id: id} = note -> {:cont, {:ok, Map.put(notes, id, note)}}
        nil -> {:halt, :error}
      end
    end)
  end

  defp instruction_row(
         %{
           "id" => id,
           "kind" => kind,
           "status" => status,
           "round" => round,
           "terminal" => terminal,
           "order" => last,
           "created_order" => first
         },
         ticket
       )
       when is_binary(id) and kind in ["stop", "resume", "ordinary"] and
              status in ["recorded", "seen", "acting", "paused", "done"] and is_integer(first) and
              is_integer(last) and first >= 0 and last >= first do
    with true <- Regex.match?(~r/\A[0-9a-f]{12}\z/, id),
         {:ok, round, terminal} <- stop_target(kind, round, terminal) do
      %{
        id: id,
        ticket: ticket,
        terminal: terminal,
        round: round,
        kind: kind,
        status: status,
        first: first,
        last: last
      }
    else
      _ -> nil
    end
  end

  defp instruction_row(_row, _ticket), do: nil

  defp stop_target("stop", round, terminal) when is_binary(round) and is_binary(terminal) do
    with {n, ""} when n > 0 <- Integer.parse(round),
         true <- Regex.match?(~r/\At[a-zA-Z0-9]+\z/, terminal) do
      {:ok, n, terminal}
    else
      _ -> :error
    end
  end

  defp stop_target(kind, nil, nil) when kind != "stop", do: {:ok, nil, ""}
  defp stop_target(_kind, _round, _terminal), do: :error

  defp tickets(opts, repo) do
    case Commands.docket(opts, repo, ["ls", "--json"]) do
      {:ok, rows} when is_list(rows) ->
        {:ok, Map.new(for %{"id" => id} = row <- rows, do: {id, row})}

      _ ->
        {:error, :tickets_unavailable}
    end
  end

  defp holds(opts, repo), do: Commands.docket(opts, repo, ["hold", "--list", "--json"])

  def select_data(ticket, {ready, capacity}) do
    row = Enum.find(ready, &match?(%{"id" => ^ticket, "status" => "open"}, &1)) || %{}

    go = is_map(row["go"]) or is_binary(row["go_from"])

    slot_free =
      case {row["pickup"], capacity} do
        {pickup, %{"granted" => grants}}
        when pickup in ["granted", "needs_design"] and is_list(grants) ->
          Enum.any?(grants, fn
            %{"ticket" => ^ticket, "job" => "design_round"} -> true
            %{"ticket" => ^ticket, "job" => "new"} -> pickup == "granted"
            _ -> false
          end)

        {"needs_design", %{"status" => "available", "remaining" => remaining} = report}
        when is_integer(remaining) and remaining > 0 ->
          not Map.has_key?(report, "granted")

        {"unclaimed",
         %{"total" => nil, "limit" => nil, "status" => "global limit unset"} = report} ->
          case report do
            %{"repo_limit" => nil} ->
              true

            %{"repo_limit" => limit, "repo_running" => running}
            when is_integer(limit) and is_integer(running) and running >= 0 ->
              running < limit

            _ ->
              false
          end

        _ ->
          false
      end

    %{
      go: go,
      unclaimed:
        (row["pickup"] in ["granted", "unclaimed"] or design_can_start?(row)) and
          row["pulls_checked"] == true,
      slot_free: slot_free
    }
  end

  def design_can_start?(row),
    do:
      row["pickup"] == "needs_design" and row["why"] in ["missing", "incomplete", "not_approved"]

  defp route(%{"source" => "parked"}), do: {:ok, %{parked: true, coordinator: false}}

  defp route(%{"source" => "covered"} = route),
    do: {:ok, %{parked: false, coordinator: Map.has_key?(route, "warning")}}

  defp route(%{"source" => "unreachable", "reason" => "No coordinator is running"}),
    do: route(%{"source" => "covered"})

  defp route(%{"source" => _}), do: {:ok, %{parked: false, coordinator: true}}
  defp route(_), do: {:error, :missing_route}

  # A repo's notes by stage, from the `x-house.differences` list in its factory file. Only
  # stages an agent works may carry a note: the runner has nobody to hand the others to.
  def notes(opts, repo) do
    case house(opts, repo) do
      {:ok, house} -> notes_in(house)
      _ -> {:error, {:repo_notes, "the file cannot be read"}}
    end
  end

  defp notes_in(%{"x-house" => %{"differences" => rows}}) when is_list(rows) do
    Enum.reduce_while(rows, {:ok, []}, fn
      %{"stage" => stage, "note" => note}, {:ok, notes}
      when stage in @agent_stages and is_binary(note) ->
        if String.trim(note) == "" or String.contains?(note, ["\n", "\r", "\0"]),
          do:
            {:halt, {:error, {:repo_notes, "a note on stage #{stage} is not one line of text"}}},
          else: {:cont, {:ok, [{stage, note} | notes]}}

      %{"stage" => stage, "note" => _}, _ when stage in @no_agent_stages ->
        {:halt, {:error, {:repo_notes, "a note is on stage #{stage}, which no agent works"}}}

      _, _ ->
        {:halt, {:error, {:repo_notes, "a differences entry is not a known stage with a note"}}}
    end)
    |> case do
      {:ok, notes} -> {:ok, Enum.reverse(notes)}
      error -> error
    end
  end

  defp notes_in(%{"x-house" => %{"differences" => _}}),
    do: {:error, {:repo_notes, "differences is not a list"}}

  defp notes_in(%{}), do: {:ok, []}

  defp house(opts, repo) do
    path = Path.join([repo, ".factory", "imports", "house.yaml"])

    case File.lstat(path) do
      {:error, :enoent} ->
        {:ok, %{}}

      {:ok, %{type: :regular}} ->
        case Commands.yaml(opts, repo, path, "parse_yaml_mapping") do
          {:ok, %{} = data} -> {:ok, data}
          error -> {:error, error}
        end

      error ->
        {:error, error}
    end
  end
end
