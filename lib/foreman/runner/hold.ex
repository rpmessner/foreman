defmodule Foreman.Runner.Hold do
  @moduledoc false
  alias Foreman.{BuildGuards, BuildMachine}
  alias Foreman.Runner.{AgentResult, Commands, Drive, Lines, Packet, Records, RepoFacts}

  defp observe_resume(opts, ctx) do
    opts
    |> resume_candidates(ctx.repo, ctx.record, ctx.ticket)
    |> Enum.find_value(fn data ->
      id = data.resume.id
      reason = "Owner resume instruction #{id}"
      evidence = "verified stop #{data.stop.id}"
      data = Map.merge(data, %{reason: reason, evidence: evidence, return_to: ctx.return_to})

      cond do
        BuildGuards.matching_completed_resume?(data) and is_nil(data.docket_hold) ->
          {:owner_released, data}

        replayable_resume?(data) and not replay_attempted?(ctx.record, id) ->
          {:owner_released, Map.put(data, :replay_done, true)}

        BuildGuards.check(:matching_owner_stop, data, nil) and
            Enum.any?(ctx.record.instructions, &match?(%{"id" => ^id, "kind" => "resume"}, &1)) ->
          {:owner_resume, data}

        true ->
          nil
      end
    end)
  end

  def observe(
        opts,
        %{record: %{hold: %{"cause" => "owner", "fact" => "stop instruction " <> stop}}} = ctx
      ) do
    continue_stop(opts, ctx.repo, ctx.ticket, ctx.record, stop) || observe_resume(opts, ctx)
  end

  def observe(opts, %{record: %{hold: %{} = hold} = record, return_to: return_to} = ctx) do
    agent = Enum.find(record.hold_runner, &recovery_agent?/1)

    cond do
      hold["recovery"] == nil and not is_nil(agent) and
          linkable_hold?(hold, record.docket_hold) ->
        {:link_recovery, %{address: agent["terminal"]}}

      record.docket_hold == nil and (hold["cause"] == "owner" or record.recovery != nil) and
          not instruction_pending?(record) ->
        owner_release(opts, ctx, return_to)

      hold["cause"] == "owner" or record.recovery != nil or hold["recovery"] == nil ->
        nil

      true ->
        case recovery_result(opts, ctx) do
          {:recovery_resume, _} when record.docket_hold == nil ->
            owner_release(opts, ctx, return_to)

          event ->
            event
        end
    end
  end

  def observe(_opts, _ctx), do: nil

  defp owner_release(opts, ctx, return_to) do
    case waiting_on(ctx.record) do
      {:ask, id} ->
        if ask_state(opts, ctx, id) == :resolved do
          {:owner_answered,
           %{
             return_to: return_to,
             waits_on: id,
             reason: "Owner resolved #{id}",
             evidence: "Docket ask #{id} is resolved"
           }}
        end

      :unlinked ->
        {:owner_released,
         %{
           return_to: return_to,
           reason: "Docket hold released",
           evidence: "docket hold --list: #{ctx.ticket} has no active hold"
         }}

      :unknown ->
        nil
    end
  end

  defp waiting_on(%{recovery: %{"outcome" => "owner", "evidence" => evidence}})
       when is_binary(evidence) do
    case JSON.decode(evidence) do
      {:ok, %{"waits_on" => id}} when is_binary(id) -> {:ask, id}
      _ -> :unknown
    end
  end

  defp waiting_on(%{recovery: %{"outcome" => "owner"}}), do: :unknown

  defp waiting_on(%{hold: %{"fact" => "owner_hold (docket), waits on " <> id}}) do
    if ask_kind(id), do: {:ask, id}, else: :unlinked
  end

  defp waiting_on(_), do: :unlinked

  defp ask_kind(id) when is_binary(id) do
    case Regex.run(~r/\A[a-z][a-z0-9_]*-([qs])-[0-9a-fA-F]{16}\z/, id) do
      [_, "q"] -> "question"
      [_, "s"] -> "step"
      _ -> nil
    end
  end

  defp ask_kind(_), do: nil

  def read_ask(opts, ctx, id) do
    ticket = ctx.ticket

    with kind when is_binary(kind) <- ask_kind(id),
         {:ok, %{"id" => ^id, "ticket" => ^ticket} = ask} <-
           Commands.docket(opts, ctx.repo, [kind, "show", id, "--json"]) do
      {:ok, kind, ask}
    else
      _ -> :unverified
    end
  end

  defp ask_state(opts, ctx, id) do
    with {:ok, kind, ask} <- read_ask(opts, ctx, id) do
      case {kind, ask} do
        {"question", %{"status" => "answered"}} -> :resolved
        {"question", %{"status" => state}} when state in ["open", "needs_evidence"] -> :open
        {"step", %{"state" => "done"}} -> :resolved
        {"step", %{"state" => "open"}} -> :open
        _ -> :unknown
      end
    else
      _ -> :unknown
    end
  end

  defp instruction_pending?(%{
         hold: %{"fact" => "instruction " <> fact},
         instructions: instructions
       }) do
    [id | _] = String.split(fact, " ")
    Enum.any?(instructions, &(&1["id"] == id))
  end

  defp instruction_pending?(_record), do: false

  defp recovery_agent?(entry), do: match?(%{"kind" => "agent", "worker" => "recovery"}, entry)

  defp recovery_result(opts, ctx) do
    worker_ctx = put_in(ctx.record.runner, ctx.record.hold_runner)

    linked = ctx.record.hold["recovery"]
    is_linked = &match?(%{"kind" => "agent", "worker" => "recovery", "terminal" => ^linked}, &1)

    with {:result, result} <- AgentResult.read(opts, worker_ctx, "recovery", is_linked),
         {:ok, %{stdout: stdout}} <-
           Commands.script(
             opts,
             ctx.repo,
             "validate_result.py",
             ["recovery", result.path],
             :read_only
           ),
         {:ok, %{"outcome" => outcome, "reason" => reason, "evidence" => evidence} = row} <-
           JSON.decode(stdout),
         {:ok, ^row} <- JSON.decode(result.text),
         :ok <- Drive.unchanged(result) do
      data = %{return_to: ctx.return_to, reason: reason, evidence: evidence, result: result}

      case outcome do
        "resume" ->
          target = return_to(%{"state" => row["resume_at"]})

          cond do
            target != ctx.return_to ->
              {:notice, "resume must name #{ctx.return_to}, the interrupted state"}

            instruction_pending?(ctx.record) ->
              {:notice, "the owner instruction still has no recorded outcome"}

            true ->
              {:recovery_resume, Map.put(data, :target, target)}
          end

        "owner" ->
          id = row["waits_on"]

          if ask_state(opts, ctx, id) in [:open, :resolved],
            do: {:recovery_owner, Map.put(data, :waits_on, id)},
            else:
              {:notice,
               "recovery owner result lacks a verified waits_on question or step on #{ctx.ticket}"}

        "abandon" ->
          {:notice, "abandon lacks recorded owner authorization"}

        _ ->
          {:notice, "invalid recovery result"}
      end
    else
      status when status in [:not_started, :waiting] -> nil
      {:failure, _, reason} -> {:notice, reason}
      _ -> {:notice, "invalid or unverified recovery result"}
    end
  end

  def return_to(hold) do
    Enum.find(
      BuildMachine.__fsm__(:states) -- [:waiting, :done, :abandoned, :asked, :held],
      &(Atom.to_string(&1) == hold["state"])
    )
  end

  def run({:log_hold, _}, %{data: %{continue_stop: true}}, _opts), do: {:ok, []}

  def run(
        {:log_hold, _},
        %{data: %{cause: "owner", instruction: %{"kind" => "stop", "id" => id}}} = ctx,
        opts
      ),
      do: log(opts, put_in(ctx.data.fact, "stop instruction #{id}"))

  def run({:log_hold, _}, %{data: %{cause: "owner", docket_hold: expected}} = ctx, opts) do
    with {:ok, ^expected} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket) do
      data =
        Map.merge(ctx.data, %{
          cause: "owner",
          fact: "owner_hold (docket), waits on #{expected["waits_on"] || "owner"}"
        })

      log(opts, %{ctx | data: data})
    else
      _ -> {:error, :hold_changed}
    end
  end

  def run({:log_hold, _}, ctx, opts), do: log(opts, ctx)

  def run(
        {:instruct_stop, _},
        %{data: %{instruction: %{"kind" => "stop", "id" => id}}} = ctx,
        opts
      ) do
    with :ok <- Drive.repo_clear(opts, ctx),
         :ok <- verify_continue_stop(opts, ctx, id) do
      done(instruct(opts, ctx, ["stop", ctx.ticket, id], id))
    end
  end

  def run({:instruct_stop, _}, _ctx, _opts), do: {:ok, []}

  def run({:instruct_resume, _}, ctx, opts) do
    steps = [{"recorded", "seen"}, {"seen", "acting"}, {"acting", "done"}]
    id = ctx.data.resume.id

    steps
    |> Enum.drop_while(fn {from, _} -> from != ctx.data.resume.status end)
    |> Enum.reduce_while({:ok, []}, fn {from, to}, _ ->
      with :ok <- Drive.repo_clear(opts, ctx),
           true <- Records.current?(ctx.repo, ctx.ticket, ctx.record),
           {:ok, fresh} <- current_resume(opts, ctx, id),
           true <- BuildGuards.check(:matching_owner_stop, fresh, nil),
           true <- fresh.docket_hold == ctx.data.docket_hold and fresh.resume.status == from,
           {:ok, []} <-
             done(
               instruct(
                 opts,
                 ctx,
                 ["outcome", ctx.ticket, id, to, "--evidence", ctx.data.evidence],
                 id
               )
             ) do
        {:cont, {:ok, []}}
      else
        _ -> {:halt, {:error, :resume_outcome_unverified}}
      end
    end)
  end

  def run({:docket_hold, _}, ctx, opts) do
    %{cause: cause, reason: reason} = ctx.data

    with :ok <- Drive.clear(opts, ctx) do
      done(
        Commands.docket(opts, ctx.repo, [
          "hold",
          ctx.ticket,
          "--reason",
          "#{cause}: #{single_line(reason)}",
          "--json"
        ])
      )
    end
  end

  def run({:start_recovery, _}, ctx, opts) do
    head = ctx.record[:head] || get_in(ctx.record, [:fields, "Base SHA"]) || "unknown"
    hold = Map.take(ctx.data, [:cause, :return_to, :fact, :reason])
    instruction = ctx.data[:instruction]

    evidence = "## Interrupted build\n\n```json\n#{JSON.encode!(hold)}\n```\n"

    evidence =
      evidence <>
        question_evidence(ctx) <>
        instruction_evidence(ctx.ticket, instruction) <> stopped_screen(opts, ctx)

    ctx = Map.put(ctx, :packet_evidence, evidence)

    with {:ok, [{:agent, "recovery", address}] = notices} <- Drive.start_recovery(opts, ctx, head),
         {:ok, []} <- link_recovery(opts, ctx, address) do
      {:ok, notices}
    end
  end

  def run({:docket_release, _}, ctx, opts) do
    with :ok <- Drive.repo_clear(opts, ctx),
         :ok <- Drive.unchanged(ctx.data.result),
         {:ok, %{} = hold} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         true <- hold == ctx.record.docket_hold and runner_hold?(ctx.record.hold, hold) do
      case Commands.docket(opts, ctx.repo, ["release", ctx.ticket, "--json"]) do
        {:ok, ticket} when ticket == ctx.ticket ->
          {:ok, []}

        {:ok, _} ->
          {:error, {:result_unknown, "result unknown: check Docket hold for #{ctx.ticket}"}}

        error ->
          done(error)
      end
    else
      _ -> {:error, :hold_changed}
    end
  end

  def run({:log_recovery, _}, ctx, opts) do
    with {:ok, ctx} <- complete_resume_release(opts, ctx),
         {:ok, nil} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         :ok <- verify_completed_resume(opts, ctx),
         :ok <- verify_answer(opts, ctx) do
      log_recovery(opts, ctx, "resume", ["--resume-at", Atom.to_string(ctx.data.return_to)])
    else
      _ -> {:error, :hold_changed}
    end
  end

  def run({:wait, _}, ctx, opts) do
    with :ok <- Drive.unchanged(ctx.data.result),
         true <- ask_state(opts, ctx, ctx.data.waits_on) in [:open, :resolved] do
      # loop_record has no waits_on flag. Store a structured receipt, not an ID inferred from prose.
      evidence = JSON.encode!(%{waits_on: ctx.data.waits_on, evidence: ctx.data.evidence})
      log_recovery(opts, put_in(ctx.data.evidence, evidence), "owner", [])
    else
      _ -> {:error, :recovery_ask_unverified}
    end
  end

  def run({:log_end, _}, ctx, opts) do
    with :ok <- Drive.repo_clear(opts, ctx),
         address when is_binary(address) <- Drive.terminal(opts),
         {:ok, fact} <- Records.owner_abandonment(ctx.record, ctx.ticket),
         # Re-read docket just before acting: same pending id, build and acceptance.
         {:ok, ^fact} <- abandon_row(opts, ctx, fact["id"]) do
      evidence = JSON.encode!(%{owner_abandonment: fact})

      done(
        Commands.script(
          opts,
          ctx.repo,
          "loop_record.py",
          [
            "stage",
            ctx.ticket,
            "--to",
            "end",
            "--reason",
            "owner abandoned",
            "--evidence",
            single_line(evidence),
            "--foreman",
            address
          ],
          {:may_act, "#{Packet.loop(ctx)} end"}
        )
      )
    else
      {:error, _} = error -> error
      _ -> {:error, :owner_abandonment_unverified}
    end
  end

  def run({:retire_keep, _}, ctx, opts) do
    with :ok <- Drive.repo_clear(opts, ctx),
         {:ok, fact, status} <- Records.abandonment_end(ctx.repo, ctx.ticket) do
      case status do
        "handled" ->
          {:ok, []}

        "retired" ->
          abandon_outcome(opts, ctx, fact)

        "attempted" ->
          {:error, {:result_unknown, "Check interrupted abandon retirement for #{ctx.ticket}"}}

        nil ->
          timeouts = Map.put_new(Keyword.get(opts, :script_timeouts, %{}), "closeout.py", 180_000)

          with {:ok, []} <- retire_receipt(opts, ctx, "attempted"),
               :ok <- Drive.repo_clear(opts, ctx),
               {:ok, ^fact, "attempted"} <- Records.abandonment_end(ctx.repo, ctx.ticket),
               {:ok, []} <-
                 done(
                   Commands.script(
                     Keyword.put(opts, :script_timeouts, timeouts),
                     ctx.repo,
                     "closeout.py",
                     ["retire", ctx.ticket, "--keep", fact["reason"], "--abandon"],
                     {:may_act, "abandon retirement for #{ctx.ticket}"}
                   )
                 ),
               {:ok, []} <- retire_receipt(opts, ctx, "retired") do
            abandon_outcome(opts, ctx, fact)
          else
            {:error, _} = error -> error
            _ -> {:error, :abandon_end_changed}
          end
      end
    end
  end

  # Tell docket the abandonment was carried out, once, and only after the worktree,
  # branch and terminal are verified gone.
  defp abandon_outcome(opts, ctx, %{"id" => id, "acceptance" => acceptance} = fact) do
    handled = Map.put(fact, "state", "handled")
    detail = "retired by closeout.py retire --keep --abandon; worktree, branch and terminal gone"

    with :ok <- Drive.repo_clear(opts, ctx),
         {:retired, true} <- {:retired, Records.abandon_retired?(opts, ctx.repo, ctx.ticket)},
         {:ok, ^fact, "retired"} <- Records.abandonment_end(ctx.repo, ctx.ticket),
         _ =
           Commands.script(
             opts,
             ctx.repo,
             "instruct.py",
             ["abandon-outcome", ctx.ticket, id, "--acceptance", acceptance, "--detail", detail],
             {:may_act, "docket abandonment outcome for #{ctx.ticket}"}
           ),
         # The script's answer is not trusted alone: docket must list the row as handled.
         {:ok, ^handled} <- abandon_row(opts, ctx, id) do
      retire_receipt(opts, ctx, "handled")
    else
      {:retired, false} ->
        {:error,
         {:result_unknown,
          "Abandon retirement for #{ctx.ticket} is not verified; outcome not recorded"}}

      {:error, _} = error ->
        error

      _ ->
        {:error,
         {:result_unknown, "Abandonment outcome for #{ctx.ticket} is not confirmed in docket"}}
    end
  end

  defp abandon_row(opts, ctx, id) do
    with {:ok, rows} when is_list(rows) <-
           Commands.docket(opts, ctx.repo, ["instruction", "list", ctx.ticket, "--json"]),
         [row] <- Enum.filter(rows, &match?(%{"id" => ^id}, &1)) do
      {:ok, Records.abandon_row(row)}
    else
      _ -> {:error, :owner_abandonment_unverified}
    end
  end

  defp retire_receipt(opts, ctx, outcome) do
    path = Packet.loop(ctx)
    fields = JSON.encode!(%{worker: "retire-keep", path: path, outcome: outcome})

    done(
      Commands.script(
        opts,
        ctx.repo,
        "loop_record.py",
        ["runner", ctx.ticket, "result", fields],
        {:may_act, "#{path} abandon retirement #{outcome}"}
      )
    )
  end

  defp log_recovery(opts, ctx, outcome, extra) do
    event(opts, ctx, "recovery", [
      "--outcome",
      outcome,
      "--reason",
      single_line(ctx.data.reason),
      "--evidence",
      single_line(ctx.data.evidence) | extra
    ])
  end

  def recovery_clear(opts, ctx) do
    expected = %{"cause" => ctx.data.cause, "reason" => single_line(ctx.data.reason)}

    with :ok <- Drive.repo_clear(opts, ctx),
         {:ok, %{} = hold} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         true <- runner_hold?(expected, hold) and hold["by"] == Drive.terminal(opts) do
      :ok
    else
      _ -> {:error, :hold_changed}
    end
  end

  defp runner_hold?(record, hold),
    do:
      hold["waits_on"] == "rescope" and
        hold["reason"] == "#{record["cause"]}: #{record["reason"]}"

  def log(opts, ctx) do
    %{cause: cause, return_to: state, fact: fact, reason: reason} = ctx.data

    event(opts, ctx, "hold", [
      "--cause",
      cause,
      "--state",
      Atom.to_string(state),
      "--fact",
      single_line(fact),
      "--reason",
      single_line(reason)
    ])
  end

  defp event(opts, ctx, event, fields) do
    with :ok <- Drive.repo_clear(opts, ctx),
         address when is_binary(address) <- Drive.terminal(opts) do
      done(
        Commands.script(
          opts,
          ctx.repo,
          "loop_record.py",
          ["event", ctx.ticket, event, "--foreman", address | fields],
          {:may_act, "#{Packet.loop(ctx)} #{event}"}
        )
      )
    else
      nil -> {:error, :missing_foreman_address}
      error -> error
    end
  end

  def link_recovery(opts, ctx, address) do
    with {:ok, record} <- Records.active_hold(ctx.repo, ctx.ticket),
         %{"terminal" => ^address} <- Enum.find(record.hold_runner, &recovery_agent?/1),
         {:ok, docket} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         true <- linkable_hold?(record.hold, docket) do
      case record.hold["recovery"] do
        ^address ->
          {:ok, []}

        nil ->
          event(opts, ctx, "hold-recovery", [
            "--hold-index",
            Integer.to_string(record.hold_index),
            "--recovery",
            address
          ])

        _ ->
          {:error, :recovery_link_conflict}
      end
    else
      _ -> {:error, :recovery_link_unverified}
    end
  end

  defp linkable_hold?(_record, nil), do: true

  defp linkable_hold?(record, docket) do
    runner_hold?(record, docket) and record["foreman"] == docket["by"]
  end

  defp verify_answer(opts, %{data: %{waits_on: id}} = ctx) do
    if waiting_on(ctx.record) == {:ask, id} and ask_state(opts, ctx, id) == :resolved,
      do: :ok,
      else: {:error, :recovery_ask_unverified}
  end

  defp verify_answer(_opts, %{from: :held, record: record}) do
    if waiting_on(record) == :unlinked, do: :ok, else: {:error, :recovery_ask_unverified}
  end

  defp verify_answer(_opts, _ctx), do: :ok

  defp instruct(opts, ctx, args, id) do
    timeouts = Map.put_new(Keyword.get(opts, :script_timeouts, %{}), "instruct.py", 180_000)

    Commands.script(
      Keyword.put(opts, :script_timeouts, timeouts),
      ctx.repo,
      "instruct.py",
      args,
      {:may_act, "instruction #{id} status and Docket hold for #{ctx.ticket}"}
    )
  end

  defp complete_resume_release(opts, %{data: %{replay_done: true, resume: %{id: id}}} = ctx) do
    with false <- replay_attempted?(ctx.record, id),
         :ok <- Drive.repo_clear(opts, ctx),
         true <- current_replay?(opts, ctx, id),
         {:ok, claimed} <- claim_resume_replay(opts, ctx, id),
         :ok <- Drive.repo_clear(opts, claimed),
         true <- current_replay?(opts, claimed, id) do
      instruct(
        opts,
        claimed,
        ["outcome", ctx.ticket, id, "done", "--evidence", ctx.data.evidence],
        id
      )

      case RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket) do
        {:ok, nil} ->
          {:ok, claimed}

        _ ->
          link = ctx.data.docket_hold["waits_on"]

          Lines.recovery_notice(
            opts,
            ctx.repo,
            ctx.ticket,
            "Resume #{id} is done but hold #{link} remains"
          )

          {:error, :hold_changed}
      end
    else
      _ -> {:error, :resume_outcome_unverified}
    end
  end

  defp complete_resume_release(_opts, ctx), do: {:ok, ctx}

  defp current_replay?(opts, ctx, id) do
    with {:ok, fresh} <- current_resume(opts, ctx, id) do
      replayable_resume?(fresh) and fresh.docket_hold == ctx.data.docket_hold and
        Records.current?(ctx.repo, ctx.ticket, ctx.record)
    else
      _ -> false
    end
  end

  defp replay_attempted?(record, id) do
    outcome = "attempted:#{id}"

    Enum.any?(
      record.hold_runner,
      &match?(%{"kind" => "result", "worker" => "resume-release", "outcome" => ^outcome}, &1)
    )
  end

  defp claim_resume_replay(opts, ctx, id) do
    path = Packet.loop(ctx)
    fields = %{"worker" => "resume-release", "path" => path, "outcome" => "attempted:#{id}"}
    previous = ctx.record.loop_bytes
    separator = if String.ends_with?(previous, "\n"), do: "", else: "\n"
    prefix = previous <> separator <> "- Runner: "
    size = byte_size(prefix)

    # loop_record.py appends without comparing the prior bytes. Reject any other loop change.
    with {:ok, _} <-
           Commands.script(
             opts,
             ctx.repo,
             "loop_record.py",
             ["runner", ctx.ticket, "result", JSON.encode!(fields)],
             {:may_act, "#{path} resume release attempt"}
           ),
         {:ok, <<^prefix::binary-size(size), json::binary>> = bytes} <- File.read(path),
         {:ok, %{"kind" => "result"} = receipt} <- JSON.decode(json),
         ^fields <- Map.take(receipt, Map.keys(fields)) do
      {:ok, put_in(ctx.record.loop_bytes, bytes)}
    else
      _ -> {:error, :resume_attempt_unverified}
    end
  end

  defp verify_completed_resume(opts, %{data: %{resume: %{id: id}}} = ctx) do
    with true <- Records.current?(ctx.repo, ctx.ticket, ctx.record),
         {:ok, %{docket_hold: nil} = facts} <- current_resume(opts, ctx, id),
         true <- BuildGuards.matching_completed_resume?(facts) do
      :ok
    else
      _ -> {:error, :resume_outcome_unverified}
    end
  end

  defp verify_completed_resume(_opts, %{
         record: %{hold: %{"cause" => "owner", "fact" => "stop instruction " <> _}}
       }),
       do: {:error, :resume_outcome_unverified}

  defp verify_completed_resume(_opts, _ctx), do: :ok

  defp continue_stop(
         opts,
         repo,
         ticket,
         %{docket_hold: nil, hold: %{"cause" => "owner", "fact" => "stop instruction " <> id}} =
           record,
         id
       ) do
    with {:ok, notes} <- RepoFacts.instruction_notes(opts, repo, ticket),
         %{status: status, kind: "stop", terminal: terminal, round: round} <- notes[id],
         true <- status in ["recorded", "seen"],
         %{terminal: ^terminal, round: ^round} <- stopped_build(record.fields),
         %{} = instruction <-
           Enum.find(record.instructions, &match?(%{"id" => ^id, "kind" => "stop"}, &1)) do
      {:owner_hold, %{instruction: instruction, continue_stop: true}}
    else
      _ -> nil
    end
  end

  defp continue_stop(_opts, _repo, _ticket, _record, _id), do: nil

  defp verify_continue_stop(opts, %{data: %{continue_stop: true}} = ctx, id) do
    with true <- Records.current?(ctx.repo, ctx.ticket, ctx.record),
         {:ok, nil} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         {:owner_hold, _} <-
           continue_stop(opts, ctx.repo, ctx.ticket, %{ctx.record | docket_hold: nil}, id) do
      :ok
    else
      _ -> {:error, :owner_stop_changed}
    end
  end

  defp verify_continue_stop(_opts, _ctx, _id), do: :ok

  defp replayable_resume?(%{stop: %{id: stop}, docket_hold: hold} = data) do
    link = "instruction:#{stop}"
    BuildGuards.matching_completed_resume?(data) and match?(%{"waits_on" => ^link}, hold)
  end

  defp current_resume(opts, ctx, id) do
    with {:ok, hold} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         record = %{ctx.record | docket_hold: hold},
         %{} = facts <-
           Enum.find(
             resume_candidates(opts, ctx.repo, record, ctx.ticket),
             &(&1.resume.id == id)
           ) do
      {:ok, facts}
    else
      _ -> {:error, :instruction_history_unavailable}
    end
  end

  defp resume_candidates(
         opts,
         repo,
         %{hold: %{"fact" => "stop instruction " <> id}, fields: fields} = record,
         ticket
       ) do
    with {:ok, notes} <- RepoFacts.instruction_notes(opts, repo, ticket),
         %{kind: "stop"} = stop <- notes[id],
         %{} = build <- stopped_build(fields) do
      newer_stop? =
        Enum.any?(notes, fn {_, row} -> row.kind == "stop" and row.first > stop.first end)

      for {_, resume} <- Enum.sort_by(notes, fn {_, row} -> row.first end),
          resume.kind == "resume" do
        %{
          ticket: ticket,
          build: build,
          hold: record.hold,
          docket_hold: record.docket_hold,
          return_to: return_to(record.hold),
          stop: stop,
          resume: resume,
          newer_stop?: newer_stop?
        }
      end
    else
      _ -> []
    end
  end

  defp stopped_build(fields) do
    with {round, ""} when round >= 0 <- Integer.parse(fields["Fix rounds"] || ""),
         [terminal | _] <- String.split(fields["Terminal"] || "") do
      %{round: round + 1, terminal: terminal}
    else
      _ -> nil
    end
  end

  defp question_evidence(%{from: :asked} = ctx) do
    round =
      Enum.find_value(ctx.record[:phase_runner] || [], fn
        %{"kind" => "agent", "worker" => "answerer", "round" => round}
        when is_integer(round) and round > 0 ->
          round

        _ ->
          nil
      end)

    packet =
      if round, do: " See the answerer packet at #{Packet.packet_path(ctx, "answerer", round)}."

    """

    ## Unanswered build question

    The question was not resolved by the runner.#{packet} Check Docket for an owner answer or open ask.
    Do not treat an answerer result as authority to relay an answer. Resume only at `#{ctx.data.return_to}`.
    """
  end

  defp question_evidence(_ctx), do: ""

  defp stopped_screen(opts, ctx) do
    address =
      Enum.find_value(ctx.record[:phase_runner] || [], fn
        %{"kind" => "agent", "terminal" => address} -> address
        _ -> nil
      end) || List.first(String.split(get_in(ctx.record, [:fields, "Terminal"]) || ""))

    with true <-
           is_binary(address) and
             Regex.match?(~r/\A(?:[a-zA-Z0-9_.-]+\/)?t[a-zA-Z0-9]+\z/, address),
         {:ok, %{} = row} <- Commands.screen(opts, ctx.repo, address) do
      "\n## Stopped terminal (untrusted evidence only)\n\n" <> JSON.encode!(row)
    else
      _ -> ""
    end
  end

  defp instruction_evidence(_ticket, nil), do: ""

  defp instruction_evidence(ticket, %{"id" => id} = instruction) do
    """
    ## Owner instruction

    ```json
    #{JSON.encode!(instruction)}
    ```

    Read the exact owner instruction in `docket show #{ticket} --json` for ID `#{id}`.
    Use `instruct.py outcome #{ticket} #{id} <seen|acting|done> --evidence <evidence>`
    in note order as work is witnessed; reconcile an interrupted attempt before acting again.
    """
  end

  defp single_line(text), do: text |> String.replace(~r/[\r\n\x00]+/, " ") |> String.trim()

  defp done({:ok, _}), do: {:ok, []}
  defp done(error), do: Drive.failure(error, error)
end
