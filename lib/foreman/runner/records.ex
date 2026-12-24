defmodule Foreman.Runner.Records do
  @moduledoc false
  alias Foreman.Runner.{Commands, Design, Packet, RepoFacts}

  @research_reason "owner accepted the research results"
  @send_back_reason "owner sent back the retired research build"

  @stage_states %{
    "select" => :briefing,
    "prepare" => :briefing,
    "design" => :designing,
    "build" => :building,
    "review" => :reviewing,
    "correct" => :correcting,
    "try-it" => :trying,
    "publish" => :writing_pr,
    "merge-approval" => :awaiting_approve,
    "integrate" => :merging,
    "close-out" => :closing,
    "end" => :done
  }
  @ticket ~r/\A[a-z0-9][a-z0-9_.-]*\z/
  @head ~r/\b[0-9a-f]{40}\b/
  @pull ~r{https://github\.com/[\w.-]+/[\w.-]+/pull/[0-9]+\b}
  @report ~r/\Areport(?:-r([2-9]|[1-9][0-9]+))?\.md\z/

  def ticket?(ticket), do: is_binary(ticket) and Regex.match?(@ticket, ticket)

  def read(opts, repo, mode, tickets \\ %{}) do
    opts = Keyword.put(opts, :observe_only, mode != :driving)
    root = Path.join(repo, "builds")

    with {:ok, %{type: :directory}} <- File.lstat(root),
         {:ok, dirs} <- File.ls(root) do
      for ticket <- dirs,
          ticket?(ticket),
          dir = Path.join(root, ticket),
          match?({:ok, %{type: :directory}}, File.lstat(dir)),
          path = Path.join(dir, "loop.md"),
          File.lstat(path) != {:error, :enoent},
          into: %{} do
        opts =
          Keyword.put(
            opts,
            :research_ticket?,
            RepoFacts.research_ticket?(ticket, tickets[ticket])
          )

        {ticket, read_build(opts, repo, ticket, dir, path)}
      end
    else
      _ -> %{}
    end
  end

  def current?(repo, ticket, %{stage: nil}) do
    path = loop_path(repo, ticket)
    File.lstat(path) == {:error, :enoent} and safe_parent?(Path.dirname(path))
  end

  def current?(repo, ticket, %{loop_bytes: expected} = record) do
    path = loop_path(repo, ticket)

    safe_parent?(Path.dirname(path)) and regular?(path) and File.read(path) == {:ok, expected} and
      (not is_binary(record[:report]) or regular?(record.report))
  end

  def research_closeout(%{
        "from" => "review",
        "to" => "close-out",
        "reason" => @research_reason,
        "evidence" => id
      }) do
    if RepoFacts.research_review_id?(id), do: id
  end

  def research_closeout(_), do: nil

  def research_retired?(repo, ticket, review) do
    path = loop_path(repo, ticket)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, text} <- File.read(path),
         {:ok, %{stages: [ending, closing | _]}} <- parse_log(text),
         ^review <- research_closeout(closing) do
      match?(
        %{
          "from" => "close-out",
          "to" => "end",
          "reason" => @research_reason,
          "evidence" => ^review
        },
        ending
      )
    else
      _ -> false
    end
  end

  def research_send_back(%{
        "from" => "review",
        "to" => "prepare",
        "reason" => @send_back_reason,
        "evidence" => evidence
      })
      when is_binary(evidence) do
    with [id, "launch.py " <> form] <- String.split(evidence, "; ", parts: 2),
         true <- String.starts_with?(form, ["prepare --name ", "go --name "]),
         true <- RepoFacts.research_review_id?(id) do
      id
    else
      _ -> nil
    end
  end

  def research_send_back(_), do: nil

  def research_attempt(ctx, review) do
    %{
      "worker" => "research-prepare",
      "path" => Packet.loop(ctx) <> "#" <> review,
      "outcome" => "attempted",
      "kind" => "result"
    }
  end

  def research_attempted?(rows) do
    Enum.any?(
      rows,
      &match?(%{"kind" => "result", "worker" => "research-prepare", "outcome" => "attempted"}, &1)
    )
  end

  def research_resources(
        opts,
        repo,
        ticket,
        %{stage: %{"to" => "review"}, fields: fields} = record
      ) do
    with true <- current?(repo, ticket, record),
         {:ok, %{type: :regular, links: 1}} <- File.lstat(loop_path(repo, ticket)),
         %{"Tickets" => ^ticket, "Worktree" => "/" <> _ = tree, "Branch" => branch} <- fields,
         true <- File.lstat(tree) == {:error, :enoent},
         {:ok, checkout} <- RepoFacts.research_checkout(opts, repo),
         {:ok, _} <-
           Commands.argv(
             opts,
             checkout,
             ["git", "check-ref-format", "refs/heads/" <> branch],
             :read_only
           ),
         {:ok, %{stdout: ""}} <-
           Commands.argv(opts, checkout, ["git", "branch", "--list", "--", branch], :read_only),
         true <- retired_terminal?(opts, repo, fields, record.loop_bytes) do
      %{worktree: :gone, branch: :gone, terminal: :gone}
    else
      _ -> nil
    end
  end

  def research_resources(_opts, _repo, _ticket, _record), do: nil

  defp retired_terminal?(opts, repo, fields, text) do
    with value when is_binary(value) <- research_terminal(fields, text),
         [address | _] <- String.split(value),
         true <- Regex.match?(~r/\A(?:[\w.-]+\/)?t[a-zA-Z0-9]+\z/, address),
         {:ok, %{"terminals" => terminals}} when is_list(terminals) <-
           Commands.all_terminals(opts, repo) do
      Enum.all?(terminals, fn
        %{"address" => listed} when is_binary(listed) and listed != "" -> listed != address
        _ -> false
      end)
    else
      _ -> false
    end
  end

  defp research_terminal(fields, text) do
    # Like dispatch, use the latest restart in this round; a restart without
    # an address does not prove the previous address is still authoritative.
    round = text |> String.split("\n- Round HEAD: ") |> List.last()

    case String.split(round, "\n- Restart: ") do
      [_] ->
        fields["Terminal"]

      [_ | restarts] ->
        latest = restarts |> List.last() |> Packet.fields_in()
        latest["Terminal"] || latest["Restart terminal"]
    end
  end

  def research_prepared(ctx, review, attempt) do
    path = Packet.loop(ctx)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, text} <- File.read(path),
         {:ok, %{stages: [latest | previous], runner: runner}} <- parse_log(text),
         ^review <- research_send_back(latest),
         true <- Enum.reverse(previous) == ctx.record.stages,
         true <- Enum.any?(runner, &(Map.delete(&1, "at") == attempt)),
         %{ticket: ticket, record: %{fields: %{"Build name" => name, "Branch" => branch}}} <- ctx,
         %{"Tickets" => ^ticket, "Build name" => ^name, "Branch" => ^branch, "Brief" => brief} =
           fields <-
           Packet.fields_in(text),
         true <- brief != ctx.record.fields["Brief"],
         true <- Path.dirname(brief) == Packet.dir(ctx) and regular?(brief) do
      {:ok, fields}
    else
      _ -> :unverified
    end
  end

  defp loop_path(repo, ticket), do: Path.join([repo, "builds", ticket, "loop.md"])

  defp safe_parent?(dir),
    do: directory_or_missing?(dir) and directory_or_missing?(Path.dirname(dir))

  defp directory_or_missing?(path),
    do:
      match?({:ok, %{type: :directory}}, File.lstat(path)) or
        File.lstat(path) == {:error, :enoent}

  defp regular?(path), do: match?({:ok, %{type: :regular}}, File.lstat(path))

  defp read_build(opts, repo, ticket, dir, path) do
    with {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, text} <- File.read(path),
         {:ok, log} <- parse_log(text),
         fields = Foreman.Runner.Packet.fields_in(text),
         {:ok, stage_state} <- stage_state(log, fields, %{repo: repo, ticket: ticket}),
         {internal, question} <- internal_state(stage_state, log, opts),
         state = recovered_state(internal, log.recovery),
         {:ok, extra} <- current_facts(state, log, opts, repo, ticket, dir) do
      {:ok,
       Map.merge(Map.merge(extra, question), %{
         state: state,
         follow_up_pending?: state == :done and follow_up_pending?(log.runner),
         fields: fields,
         phase_runner: log.phase_runner,
         stage: log.stage,
         stages: Enum.reverse(log.stages),
         hold: log.hold,
         hold_index: log.hold_index,
         approval_attempt: log.approval_attempt,
         hold_runner: log.hold_runner,
         recovery: log.recovery,
         runner: log.runner,
         loop_bytes: text
       })}
    else
      {:unavailable, reason} -> {:unavailable, reason}
      {:error, reason} -> {:error, reason}
      _ -> {:error, "invalid loop.md"}
    end
  end

  defp parse_log(text) do
    initial = %{
      stage: nil,
      stages: [],
      hold: nil,
      hold_index: nil,
      hold_links: %{},
      stage_index: 0,
      approval_attempt: nil,
      hold_runner: [],
      recovery: nil,
      runner: [],
      phase_runner: [],
      relays: %{},
      report: nil
    }

    text
    |> String.split("\n")
    |> Enum.reduce_while({:ok, initial}, fn line, {:ok, log} ->
      case parse_line(line, log) do
        {:ok, _} = ok -> {:cont, ok}
        error -> {:halt, error}
      end
    end)
  end

  defp parse_line("- Report: " <> report, log), do: {:ok, %{log | report: report}}

  defp parse_line("- Runner: " <> line, log) do
    case JSON.decode(line) do
      {:ok, %{"kind" => kind} = entry} when kind in ["watch", "agent", "result"] ->
        {:ok, add_runner(log, entry)}

      {:ok, %{"kind" => kind} = entry} when kind in ["relay_attempt", "relay_delivered"] ->
        with {:ok, relays} <- replay_relay(log.relays, entry) do
          {:ok, add_runner(%{log | relays: relays}, entry)}
        end

      _ ->
        {:error, "invalid Runner line in loop.md"}
    end
  end

  defp parse_line("- Approval attempt: " <> line, log) do
    case JSON.decode(line) do
      {:ok, %{"pull" => pull, "head" => head, "status" => status}}
      when is_binary(pull) and is_binary(head) ->
        pin = %{pull: pull, head: head}

        cond do
          status == "started" and Regex.match?(@pull, pull) and
              Regex.match?(~r/\A[0-9a-f]{40}\z/, head) ->
            {:ok, %{log | approval_attempt: pin}}

          status == "cleared" and log.approval_attempt == pin ->
            {:ok, %{log | approval_attempt: nil}}

          true ->
            {:error, "invalid Approval attempt line in loop.md"}
        end

      _ ->
        {:error, "invalid Approval attempt line in loop.md"}
    end
  end

  defp parse_line("- Stage log: " <> line, log) do
    index = log.stage_index + 1
    log = %{log | stage_index: index}

    case JSON.decode(line) do
      {:ok, %{"kind" => "stage", "graph" => "allowed", "from" => from, "to" => to} = stage}
      when is_binary(from) and is_binary(to) ->
        if log.stage == nil or log.stage["to"] == from or
             (log.stage["to"] == "end" and from == "start"),
           do:
             {:ok,
              %{
                log
                | stage: stage,
                  stages: [stage | log.stages],
                  approval_attempt: unresolved_approval(log.approval_attempt, stage),
                  phase_runner: [],
                  hold: if(from == "start" or to == "end", do: nil, else: log.hold),
                  recovery: nil,
                  runner: if(from == "start", do: [], else: log.runner)
              }},
           else: {:error, "discontinuous stage log in loop.md"}

      {:ok, %{"kind" => "event", "event" => "hold"} = hold} ->
        {:ok,
         %{
           log
           | hold: hold,
             hold_index: index,
             hold_runner: [],
             recovery: nil,
             hold_links: Map.put(log.hold_links, index, hold["recovery"])
         }}

      {:ok,
       %{
         "kind" => "event",
         "event" => "hold-recovery",
         "hold_index" => target,
         "recovery" => address
       }}
      when is_integer(target) and is_binary(address) ->
        case Map.fetch(log.hold_links, target) do
          {:ok, prior} when prior in [nil, address] ->
            hold =
              if log.hold && log.hold_index == target,
                do: Map.put(log.hold, "recovery", address),
                else: log.hold

            {:ok, %{log | hold: hold, hold_links: Map.put(log.hold_links, target, address)}}

          _ ->
            {:error, "invalid hold-recovery link in loop.md"}
        end

      {:ok, %{"kind" => "event", "event" => "recovery", "outcome" => "resume"} = recovery} ->
        {:ok,
         %{
           log
           | hold: nil,
             recovery: Map.put(recovery, :hold, log.hold),
             phase_runner: resume_phase(log, recovery)
         }}

      {:ok, %{"kind" => "event", "event" => "recovery", "outcome" => "owner"} = recovery} ->
        {:ok, %{log | recovery: recovery}}

      {:ok, %{"kind" => kind}} when kind in ["event", "check"] ->
        {:ok, log}

      _ ->
        {:error, "invalid or off-graph stage line in loop.md"}
    end
  end

  defp parse_line(_, log), do: {:ok, log}

  defp add_runner(log, entry) do
    %{
      log
      | runner: [entry | log.runner],
        phase_runner: [entry | log.phase_runner],
        hold_runner: if(log.hold, do: [entry | log.hold_runner], else: [])
    }
  end

  defp replay_relay(relays, %{"kind" => kind, "relay_id" => id, "terminal" => terminal} = entry)
       when map_size(entry) == 4 and is_map_key(entry, "at") do
    case {receipt_text?(id) and receipt_text?(terminal), relays[id], kind} do
      {true, nil, "relay_attempt"} ->
        {:ok, Map.put(relays, id, {:ambiguous, terminal})}

      {true, {:ambiguous, ^terminal}, "relay_delivered"} ->
        {:ok, Map.put(relays, id, {:delivered, terminal})}

      _ ->
        {:error, "invalid relay receipt history in loop.md"}
    end
  end

  defp replay_relay(_relays, _entry), do: {:error, "invalid relay receipt in loop.md"}

  defp receipt_text?(text) when is_binary(text),
    do:
      text != "" and text == String.trim(text) and not String.contains?(text, ["\r", "\n", <<0>>])

  defp receipt_text?(_), do: false

  def appended_runner?(repo, ticket, record, expected) do
    path = loop_path(repo, ticket)
    prefix = record.loop_bytes
    prefix = if prefix == "" or String.ends_with?(prefix, "\n"), do: prefix, else: prefix <> "\n"
    size = byte_size(prefix)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, <<^prefix::binary-size(size), "- Runner: ", line::binary>>} <- File.read(path),
         [json, ""] <- String.split(line, "\n"),
         {:ok, %{"at" => _} = entry} <- JSON.decode(json) do
      Map.delete(entry, "at") == expected
    else
      _ -> false
    end
  end

  defp unresolved_approval(
         %{pull: pull, head: head} = pin,
         %{"from" => "merge-approval", "to" => "integrate"} = stage
       ) do
    if stage["evidence"] == "#{pull} at #{head}", do: nil, else: pin
  end

  defp unresolved_approval(pin, _stage), do: pin

  defp resume_phase(%{hold: %{"state" => state}, phase_runner: phase}, %{"resume_at" => state})
       when state in ["designing", "building", "correcting"],
       do: Enum.reject(phase, &answerer_agent?/1)

  defp resume_phase(log, _recovery), do: log.phase_runner

  defp answerer_agent?(entry), do: match?(%{"kind" => "agent", "worker" => "answerer"}, entry)

  defp follow_up_pending?(runner) do
    Enum.any?(
      runner,
      &match?(%{"kind" => "result", "worker" => "writer", "outcome" => "evidence-written"}, &1)
    ) and
      not Enum.any?(
        runner,
        &match?(%{"kind" => "result", "worker" => "follow-up", "outcome" => "complete"}, &1)
      )
  end

  defp stage_state(%{stage: nil}, _fields, _ctx), do: {:error, "no stage in loop.md"}

  defp stage_state(%{stage: %{"to" => "design"}} = log, fields, ctx) do
    cond do
      Enum.any?(log.phase_runner, fn row ->
        match?(%{"kind" => "agent", "worker" => "briefer", "inputs" => ["picked build" | _]}, row)
      end) ->
        {:ok, :rebriefing}

      writer = Design.writer(log.phase_runner) ->
        draft = Packet.result(ctx, "writer", writer["round"], writer["inputs"])

        case Design.draft_status(log.phase_runner, draft) do
          :writing -> {:ok, :writing_design_question}
          :retired -> {:ok, :design_pick}
          _ -> {:ok, :filing_design_question}
        end

      is_binary(fields["Retiring design tip"]) ->
        {:ok, :design_pick}

      Enum.any?(log.phase_runner, fn
        %{"kind" => "agent", "worker" => "reviewer", "inputs" => ["mockups", report | _]}
        when is_binary(report) ->
          Path.basename(report) == Path.basename(log.report || "")

        _ ->
          false
      end) ->
        {:ok, :design_review}

      true ->
        {:ok, :designing}
    end
  end

  defp stage_state(%{stage: %{"to" => "end", "reason" => "owner abandoned"}}, _fields, _ctx),
    do: {:ok, :abandoned}

  defp stage_state(%{stage: %{"to" => to}}, _fields, _ctx) do
    case Map.fetch(@stage_states, to) do
      :error -> {:error, "unknown stage in loop.md: #{to}"}
      ok -> ok
    end
  end

  defp recovered_state(:awaiting_approve, %{
         "resume_at" => "merging",
         hold: %{"cause" => "result-unknown"}
       }),
       do: :merging

  defp recovered_state(:writing_pr, %{
         "resume_at" => "publishing",
         hold: %{"cause" => "result-unknown"}
       }),
       do: :publishing

  defp recovered_state(state, %{
         "resume_at" => name,
         hold: %{"cause" => "owner", "fact" => "stop instruction " <> _, "state" => name} = hold
       }) do
    Foreman.Runner.Hold.return_to(hold) || state
  end

  defp recovered_state(state, _recovery), do: state

  def active_hold(repo, ticket) do
    path = loop_path(repo, ticket)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, text} <- File.read(path),
         {:ok, %{hold: %{}, hold_index: index} = log} <- parse_log(text) do
      {:ok, Map.take(log, [:hold, :hold_runner]) |> Map.put(:hold_index, index)}
    else
      _ -> {:error, :hold_record_unavailable}
    end
  end

  @abandon_keys ~w(id kind ticket state reason acceptance build)

  # The facts row 34's guard reads: docket's typed abandonment and the build loop.md names.
  def abandon_facts(record, ticket) do
    %{
      ticket: ticket,
      build: current_build(record[:fields]),
      abandon: record[:owner_abandonment]
    }
  end

  def owner_abandonment(record, ticket),
    do: verified_abandonment(abandon_facts(record, ticket))

  def abandon_row(row), do: Map.take(row, @abandon_keys)

  # After the end is logged: the worktree, local branch and build terminal must be gone
  # before docket is told the abandonment was carried out.
  def abandon_retired?(opts, repo, ticket) do
    path = loop_path(repo, ticket)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, text} <- File.read(path),
         %{"Worktree" => "/" <> _ = tree, "Branch" => branch} = fields <-
           Foreman.Runner.Packet.fields_in(text),
         true <- File.lstat(tree) == {:error, :enoent},
         {:ok, checkout} <- RepoFacts.research_checkout(opts, repo),
         {:ok, _} <-
           Commands.argv(
             opts,
             checkout,
             ["git", "check-ref-format", "refs/heads/" <> branch],
             :read_only
           ),
         {:ok, %{stdout: ""}} <-
           Commands.argv(opts, checkout, ["git", "branch", "--list", "--", branch], :read_only) do
      retired_terminal?(opts, repo, fields, text)
    else
      _ -> false
    end
  end

  defp current_build(%{"Brief" => brief, "Terminal" => terminal})
       when is_binary(brief) and is_binary(terminal) do
    case String.split(terminal) do
      [address | _] -> %{brief: brief, terminal: address}
      _ -> nil
    end
  end

  defp current_build(_fields), do: nil

  def abandonment_end(repo, ticket) do
    path = loop_path(repo, ticket)

    with true <- safe_parent?(Path.dirname(path)) and regular?(path),
         {:ok, text} <- File.read(path),
         {:ok,
          %{stage: %{"to" => "end", "reason" => "owner abandoned", "evidence" => evidence}} = log} <-
           parse_log(text),
         true <- is_binary(evidence),
         {:ok, %{"owner_abandonment" => %{"build" => %{"terminal" => terminal}} = fact}} <-
           JSON.decode(evidence),
         # Retirement may clear the terminal; the brief still names the abandoned build.
         %{"Brief" => brief} <- Foreman.Runner.Packet.fields_in(text),
         {:ok, fact} <-
           verified_abandonment(%{
             ticket: ticket,
             build: %{brief: brief, terminal: terminal},
             abandon: fact
           }) do
      status =
        Enum.find_value(log.runner, fn
          %{"kind" => "result", "worker" => "retire-keep", "path" => ^path, "outcome" => outcome}
          when outcome in ["attempted", "retired", "handled"] ->
            outcome

          _ ->
            nil
        end)

      {:ok, fact, status}
    else
      _ -> {:error, :owner_abandonment_unverified}
    end
  end

  defp verified_abandonment(%{abandon: %{} = fact} = facts) do
    if Foreman.BuildGuards.check(:pending_abandon_for_current_build, facts, nil),
      do: {:ok, abandon_row(fact)},
      else: {:error, :owner_abandonment_unverified}
  end

  defp verified_abandonment(_facts), do: {:error, :owner_abandonment_unverified}

  defp current_facts(state, log, opts, repo, ticket, dir) do
    if (log.hold || log.approval_attempt) && !opts[:observe_only],
      do: {:ok, %{}},
      else: stage_facts(state, log, opts, repo, ticket, dir)
  end

  defp internal_state(:building, log, opts) do
    if not opts[:observe_only] and
         Enum.any?(
           log.phase_runner,
           &match?(%{"kind" => "agent", "worker" => "writer", "inputs" => ["publish" | _]}, &1)
         ) do
      {:writing_pr, %{}}
    else
      question_state(:building, log, opts)
    end
  end

  defp internal_state(:closing, log, opts) do
    # The close-out line may survive a failed end append. Resume the same
    # table effect; dispatch recognizes this prefix and writes only end.
    if not opts[:observe_only] and research_closeout(log.stage),
      do: {:reviewing, %{}},
      else: {:closing, %{}}
  end

  defp internal_state(state, log, opts), do: question_state(state, log, opts)

  defp question_state(state, log, opts) when state in [:designing, :building, :correcting] do
    case !opts[:observe_only] && Enum.find(log.phase_runner, &answerer_agent?/1) do
      %{"round" => round} = agent when is_integer(round) and round > 0 ->
        id = "answerer-#{round}"
        receipts = Enum.take_while(log.phase_runner, &(&1 != agent))
        result = Enum.find(receipts, &match?(%{"kind" => "result", "worker" => "answerer"}, &1))
        relay = Map.get(log.relays, id, :unsent)
        question = %{agent: agent, id: id, result: result, relay: relay}

        case relay do
          {:delivered, _} -> {state, %{question: question}}
          _ -> {:asked, %{return_to: state, question: question}}
        end

      agent when is_map(agent) ->
        {:asked, %{return_to: state, question: :invalid}}

      _ ->
        {state, %{}}
    end
  end

  defp question_state(state, _log, _opts), do: {state, %{}}

  defp stage_facts(:reviewing, log, opts, repo, ticket, dir) do
    if not opts[:observe_only] and (opts[:research_ticket?] or runner_reviewer?(log, opts)) do
      {:ok, %{report: report(dir, log.report), head: stage_head(log.stage)}}
    else
      reviewed_records(log, opts, repo, ticket, dir)
    end
  end

  defp stage_facts(:awaiting_approve, log, opts, repo, _ticket, _dir) do
    awaiting_approval(log, opts, repo)
  end

  defp stage_facts(state, log, opts, repo, ticket, dir)
       when state in [:building, :correcting, :designing] do
    stopped_builder_report(log, opts, repo, ticket, dir)
  end

  defp stage_facts(_, _log, _opts, _repo, _ticket, _dir), do: {:ok, %{}}

  defp runner_reviewer?(log, opts) do
    not Keyword.has_key?(opts, :effects) and
      Enum.any?(log.phase_runner, &match?(%{"kind" => "agent", "worker" => "reviewer"}, &1))
  end

  defp reviewed_records(log, opts, repo, ticket, dir) do
    with {:ok, %{"terminals" => reviewers}} when is_list(reviewers) <-
           Commands.terminals(opts, repo, ticket, ["runner.worker=reviewer"]) do
      active = Enum.filter(reviewers, &active?/1)
      agent = Enum.find(log.runner, &match?(%{"kind" => "agent", "worker" => "reviewer"}, &1))
      head = stage_head(log.stage) || (agent && agent["head"])
      round = (agent && agent["round"]) || report_round(log.report) || 1

      with {:ok, verdict} <- verdict(opts, repo, dir, round),
           :ok <- check_live_verdict(active, head, verdict, ticket) do
        {:ok,
         %{reviewers: reviewers, report: report(dir, log.report), head: head, verdict: verdict}}
      end
    else
      _ -> {:unavailable, :herdr}
    end
  end

  defp awaiting_approval(log, opts, repo) do
    case Regex.run(@pull, log.stage["evidence"] || "") do
      [url] ->
        if Keyword.fetch!(opts, :observe_only) do
          {:ok, %{head: stage_head(log.stage)}}
        else
          case Commands.pull(opts, repo, url) do
            {:ok, %{"pull" => ^url, "version" => 1} = approval} ->
              {:ok, %{approval: approval, head: stage_head(log.stage)}}

            _ ->
              {:unavailable, :pull}
          end
        end

      nil ->
        {:error, "merge-approval has no pull request in its stage evidence"}
    end
  end

  defp stopped_builder_report(log, opts, repo, ticket, dir) do
    case report(dir, log.report) do
      nil ->
        {:ok, %{report?: false}}

      path ->
        with {:ok, %{"terminals" => terminals}} when is_list(terminals) <-
               Commands.terminals(opts, repo, ticket) do
          # Do not start a reviewer while the named builder may still be writing.
          # An unrecognised live ticket terminal is not evidence of a stopped builder.
          writer_live = Enum.any?(terminals, &active?/1)
          {:ok, %{report?: not writer_live, report: path}}
        else
          _ -> {:unavailable, :herdr}
        end
    end
  end

  defp verdict(opts, repo, dir, round) when is_integer(round) and round > 0 do
    path = Path.join(dir, if(round == 1, do: "review.md", else: "review-r#{round}.md"))

    case File.lstat(path) do
      {:error, :enoent} ->
        {:ok, nil}

      {:ok, %{type: :regular}} ->
        with {:ok, %{} = verdict} <- Commands.yaml(opts, repo, path, "parse_frontmatter") do
          {:ok, verdict}
        else
          _ -> {:ok, :opaque}
        end

      _ ->
        {:error, "invalid review document path"}
    end
  end

  defp verdict(_opts, _repo, _dir, _round), do: {:error, "invalid reviewer round"}

  defp check_live_verdict([], _head, _verdict, _ticket), do: :ok
  defp check_live_verdict(_, _head, nil, _ticket), do: :ok

  defp check_live_verdict(_, head, %{"ticket" => ticket, "head" => head}, ticket)
       when is_binary(head), do: {:error, "a live reviewer and a verdict name the same head"}

  defp check_live_verdict(_, head, %{"ticket" => ticket, "head" => other}, ticket)
       when is_binary(head) and is_binary(other), do: :ok

  defp check_live_verdict(_, _head, _verdict, _ticket),
    do: {:error, "cannot reconcile the live reviewer with its verdict"}

  defp active?(%{"state" => "finished"}), do: false
  defp active?(%{"state" => "live", "status" => "done"}), do: false
  defp active?(_terminal), do: true

  defp stage_head(stage) do
    case Regex.run(@head, stage["head"] || stage["evidence"] || "") do
      [head] -> head
      nil -> nil
    end
  end

  defp report_round(nil), do: nil

  defp report_round(path) do
    case Regex.run(@report, Path.basename(path)) do
      [_] -> 1
      [_, round] -> String.to_integer(round)
      nil -> nil
    end
  end

  defp report(dir, field) do
    if report_round(field) do
      path = Path.join(dir, Path.basename(field))
      if match?({:ok, %{type: :regular}}, File.lstat(path)), do: path
    end
  end
end
