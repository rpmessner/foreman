defmodule Foreman.Connect.RunJobs do
  @moduledoc false

  alias Foreman.{Connect, Runs}

  alias Foreman.Connect.{
    Blueprint,
    Closeout,
    Execution,
    MergeGate,
    MergedWorkspace,
    PullRequest,
    QuietAgent,
    Records,
    RecordsCheckout,
    RecordsGate,
    RunLife,
    Runner,
    Session
  }

  require Logger

  @unknown_correction "Foreman was interrupted while it ran, so the result is unknown."
  @final_check_interval 30_000

  def schedule_agent_check(%{runner: nil}), do: :ok

  def schedule_agent_check(state),
    do: Process.send_after(self(), :check_agents, state.agent_check_interval)

  def check_agents(state) do
    warnings =
      MapSet.filter(
        state.agent_lookup_timeouts,
        &(record(state, &1)["status"] in ~w(working waiting))
      )

    state = %{state | agent_lookup_timeouts: warnings}

    candidates =
      for {run, record} <- (state.conversation && state.conversation.runs) || %{},
          entries = agents_to_check(state, run, record),
          entries != [],
          do:
            {run, record, Enum.map(entries, & &1["terminal"]), quiet_terminal(state, run, record)}

    case candidates do
      [] ->
        schedule_agent_check(state)
        state

      _ ->
        session = self()

        probe =
          spawn_monitor(fn ->
            for {run, record, terminals, quiet} <- candidates, Process.alive?(session) do
              {health, done} = probe_run(state.runner, state.cwd, terminals, quiet)
              send(session, {:agent_lookup, self(), run, health, {record, quiet, done}})
            end
          end)

        %{state | agent_probe: probe}
    end
  end

  # A live sibling must not reset the warning while another lookup still times out.
  defp probe_run(runner, cwd, terminals, quiet) do
    Enum.reduce_while(terminals, {nil, nil}, fn terminal, {health, done} ->
      case Runner.agent_status(runner, cwd, terminal) do
        :ended ->
          {:halt, {{:ended, terminal}, nil}}

        :timeout ->
          warning = if match?({:timeout, _}, health), do: health, else: {:timeout, terminal}
          {:cont, {warning, done}}

        :live ->
          {:cont, {health || {:live, terminal}, done}}

        {:done, _, _} = status ->
          {:cont, {health || {:live, terminal}, if(terminal == quiet, do: status, else: done)}}

        :unknown ->
          {:cont, {health, done}}
      end
    end)
  end

  def agent_lookup(state, run, health, quiet) do
    state = if health, do: agent_health(state, run, health), else: state
    observe_quiet(state, run, quiet)
  end

  defp agent_health(state, run, {result, terminal}) do
    record = record(state, run)

    case Enum.find(agents_to_check(state, run, record), &(&1["terminal"] == terminal)) do
      nil ->
        state

      _ when result == :timeout ->
        unless MapSet.member?(state.agent_lookup_timeouts, run),
          do: Session.observe(state, {:agent_lookup_timeout, terminal}, run)

        update_in(state.agent_lookup_timeouts, &MapSet.put(&1, run))

      _ when result == :live ->
        update_in(state.agent_lookup_timeouts, &MapSet.delete(&1, run))

      entry when result == :ended ->
        path = if entry["path"] == [], do: record["stage"], else: entry["path"]
        stage = if path == [], do: "root", else: Enum.join(path, "/")
        reason = "Agent #{entry["worker"]} at #{stage} (#{terminal}) ended without foreman done."
        fail_agent(state, run, reason)
    end
  end

  defp quiet_terminal(state, run, record) do
    if is_nil(state.jobs[run]), do: QuietAgent.candidate(record)
  end

  defp observe_quiet(state, run, {snapshot, terminal, {:done, _, _} = marker})
       when is_binary(terminal) do
    record = record(state, run)

    if record == snapshot and quiet_terminal(state, run, record) == terminal do
      now = System.monotonic_time(:millisecond)

      case state.agent_quiet[run] do
        {^terminal, ^marker, since} when now - since >= state.agent_quiet_after ->
          dispatch_quiet(forget_quiet(state, run), run, record, terminal, marker)

        {^terminal, ^marker, _since} ->
          state

        _ ->
          put_in(state.agent_quiet[run], {terminal, marker, now})
      end
    else
      forget_quiet(state, run)
    end
  end

  defp observe_quiet(state, run, _sample), do: forget_quiet(state, run)

  defp dispatch_quiet(state, run, record, terminal, marker) do
    case QuietAgent.action(record) do
      {:send, target, text, attempt} ->
        previous = Execution.top(record)["quiet"]

        case save(state, run, QuietAgent.track(record, terminal, attempt)) do
          {:ok, state} ->
            job(state, run, {:quiet_notice, terminal, attempt, previous}, fn ->
              Runner.quiet_notice(state.runner, state.cwd, terminal, marker, target, text)
            end)

          {:error, reason} ->
            Logger.warning("Could not save the quiet-agent notice for #{run}: #{inspect(reason)}")
            state
        end

      {:ask, content, attempt} ->
        frame = %{"type" => "ask", "kind" => "question", "run" => run, "content" => content}
        merge_request(state, run, frame, %{quiet_ask: {terminal, attempt}})
    end
  end

  defp forget_quiet(state, run), do: update_in(state.agent_quiet, &Map.delete(&1, run))

  # A root that called done has handed off to the merge gate. A retiring
  # child has handed off its result and is being ended by Foreman itself.
  defp agents_to_check(
         state,
         run,
         %{"status" => status, "execution" => %{"stack" => stack}} = record
       )
       when status in ~w(working waiting) and not is_map_key(record, "merge") do
    if state.jobs[run] in [nil, :retry],
      do: Enum.filter(stack, &(&1["state"] == "active")),
      else: []
  end

  defp agents_to_check(_state, _run, _record), do: []

  def recover(%{runner: nil} = state), do: state

  def recover(state) do
    Enum.reduce(state.conversation.runs, state, fn {run, _}, state -> reconcile(state, run) end)
  end

  def greeted(%{runner: nil} = state), do: state

  def greeted(state) do
    Enum.reduce(state.conversation.runs, state, fn
      {run, %{"merge" => _}}, state -> reconcile(state, run)
      _, state -> state
    end)
  end

  def committed(%{runner: nil} = state, _writes, _effects), do: state

  def committed(state, writes, effects) do
    state =
      Enum.reduce(effects, state, fn
        {:start, offer}, state ->
          job(state, offer["run"], {:prepare, offer}, fn ->
            Runner.prepare(state.runner, state.factory, offer)
          end)

        _, state ->
          state
      end)

    Enum.reduce(writes, state, fn
      {:persist, %{"run" => run}}, state ->
        state |> forget_quiet(run) |> reconcile(run)

      _, state ->
        state
    end)
  end

  def permit_terminal(state, run, pid) do
    with {^pid, _, {:launch, _}} <- state.jobs[run],
         %{"status" => "offered", "launch" => launch} = record <- record(state, run) do
      intent = Map.put(launch, "terminal_requested", true)

      case save(state, run, %{record | "launch" => intent}) do
        {:ok, state} -> {:reply, :ok, state}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    else
      _ -> {:reply, {:error, :not_offered}, state}
    end
  end

  def permit_merge(state, run, pid) do
    with :ready <- state.phase,
         {^pid, _, :merge_gate} <- state.jobs[run],
         {:ok, record} <- MergeGate.dispatch(record(state, run)) do
      case save(state, run, record) do
        {:ok, state} -> {:reply, :ok, state}
        {:error, reason} -> {:reply, {:verify_later, reason}, state}
      end
    else
      _ -> {:reply, :defer, state}
    end
  end

  def permit_records_merge(state, run, pid) do
    with :ready <- state.phase,
         {^pid, _, {:records, :merge}} <- state.jobs[run],
         record <- record(state, run),
         :merge <- RecordsGate.effect(record),
         false <- records_busy?(state, run),
         {:ok, state} <- save(state, run, RecordsGate.dispatch(record)) do
      {:reply, :ok, state}
    else
      true -> {:reply, {:error, "A snapshotted ticket now has an open build."}, state}
      _ -> {:reply, {:error, "Could not save the records merge dispatch."}, state}
    end
  end

  def records_timeout(state, run, ask) do
    record = record(state, run)

    case RecordsGate.expired(record, ask) do
      ^record ->
        schedule_records_timeout(record)
        state

      next ->
        update_execution(state, run, fn _ -> next end)
    end
  end

  def final_check(state, run, pid, command, status, at) do
    case state.jobs[run] do
      {^pid, _, :merge_gate} when status == :started ->
        state
        |> report_running_check(run, command, 0)
        |> schedule_final_check_tick(run, command, at)

      {^pid, _, :merge_gate} ->
        finish_final_check(state, run, status, at)

      _ ->
        state
    end
  end

  def final_check_tick(state, run, timer) do
    with %{timer: ^timer, command: command, started: started} <- state.final_checks[run],
         %{"status" => "working"} <- record(state, run) do
      state
      |> report_running_check(run, command, elapsed(started, System.monotonic_time(:millisecond)))
      |> schedule_final_check_tick(run, command, started)
    else
      _ -> state
    end
  end

  defp schedule_final_check_tick(state, run, command, started) do
    timer = state.timer.(@final_check_interval, self(), {:final_check_tick, run})
    put_in(state.final_checks[run], %{command: command, started: started, timer: timer})
  end

  defp finish_final_check(state, run, status, at) do
    case Map.pop(state.final_checks, run) do
      {%{command: command, started: started, timer: timer}, checks} ->
        :erlang.cancel_timer(timer)
        seconds = elapsed(started, at)

        Session.observe(
          state,
          {:final_check, "Final check #{status}: #{command} (#{seconds}s)."},
          run
        )

        %{state | final_checks: checks}

      {nil, _} ->
        state
    end
  end

  defp elapsed(started, at), do: div(at - started, 1_000)

  defp report_running_check(state, run, command, seconds) do
    note = "Running final checks: #{command} (#{seconds}s elapsed)."
    Session.observe(state, {:final_check, note}, run)
    check_progress(state, run, &RunLife.final_check_stage/1, note)
  end

  defp check_progress(state, run, display_stage, note) do
    case record(state, run) do
      %{"status" => "working", "stage" => stage} ->
        frame = %{
          "type" => "progress",
          "run" => run,
          "stage" => display_stage.(stage),
          "note" => note
        }

        {state, _} = Session.workspace_request(state, frame, %{final_checks?: true})
        state

      _ ->
        state
    end
  end

  defp restore_check_stage(state, run, :merge_gate) do
    # Clear even a previous session's running note. Keep the job registered
    # until this write commits so reconciliation cannot start it again.
    record = record(state, run)

    if match?([_ | _], record["merge"]["checks"]) and
         MergeGate.effect(record) in [:discover_pull, :check_answer],
       do: check_progress(state, run, &Function.identity/1, ""),
       else: state
  end

  defp restore_check_stage(state, _run, _kind), do: state

  def result(state, run, pid, result) do
    case state.jobs[run] do
      {^pid, ref, kind} ->
        Process.demonitor(ref, [:flush])
        state = restore_check_stage(state, run, kind)
        settle(drop(state, run), run, kind, result)

      _ ->
        state
    end
  end

  def down(state, ref, reason) do
    case Enum.find(state.jobs, fn {_, job} -> match?({_, ^ref, _}, job) end) do
      {run, {_, _, kind}} ->
        state =
          state
          |> finish_final_check(run, :failed, System.monotonic_time(:millisecond))
          |> restore_check_stage(run, kind)
          |> drop(run)

        message = "Workspace job exited: #{inspect(reason)}"

        if kind == :merge_gate and MergeGate.effect(record(state, run)) == :verify_dispatch,
          do: retry_later(state, run, nil, message),
          else: settle(state, run, kind, {:error, message})

      nil ->
        state
    end
  end

  def retry(state, run, summary) do
    case state.jobs[run] do
      :retry ->
        state = drop(state, run)

        case summary do
          {:closeout_result, result} -> closeout_result(state, run, result)
          {:correction_result, command, result} -> correction_result(state, run, command, result)
          _ -> reconcile(state, run, summary)
        end

      _ ->
        state
    end
  end

  defp settle(state, run, {:prepare, offer}, {:ok, launch, invocation}) do
    case record(state, run) do
      %{"status" => "offered"} = record ->
        case save(state, run, Map.put(record, "launch", launch)) do
          {:ok, state} ->
            session = self()

            job(state, run, {:launch, offer}, fn ->
              Runner.launch(state.runner, launch, offer, invocation, fn ->
                GenServer.call(session, {:permit_terminal, run}, :infinity)
              end)
            end)

          {:error, reason} ->
            reconcile(state, run, "Could not save the launch intent: #{inspect(reason)}.")
        end

      _ ->
        reconcile(state, run)
    end
  end

  defp settle(
         state,
         run,
         {:launch, offer},
         {:ok, %{"terminals" => [terminal]} = workspace, stage}
       ) do
    case record(state, run) do
      %{"status" => "offered"} ->
        frame = %{
          "type" => "progress",
          "run" => run,
          "stage" => stage,
          "note" => "Agent started."
        }

        context = %{
          started_workspace: workspace,
          offer: offer,
          observation: {:agent_started, Blueprint.root_worker(state.factory), terminal}
        }

        case Session.workspace_request(state, frame, context) do
          {state, :ok} -> state
          {state, {:error, _}} -> reconcile(state, run, "Could not record the started agent.")
        end

      _ ->
        reconcile(state, run)
    end
  end

  defp settle(state, run, {:cleanup, summary}, :ok), do: complete(state, run, summary)

  defp settle(state, run, {:cleanup, summary}, {:merged_workspace, result}),
    do: complete(state, run, summary, {:merged_workspace, result})

  defp settle(state, run, {:cleanup, summary}, {:error, reason}),
    do: retry_later(state, run, summary, reason)

  defp settle(state, run, {:launch, _}, {:error, reason, :no_terminal}),
    do: reconcile(state, run, {reason, false})

  defp settle(state, run, kind, {:ok, terminal}) when kind in [:launch_child, :attach_child] do
    worker = Execution.top(record(state, run))["worker"]

    update_execution(
      state,
      run,
      &Execution.attached(&1, terminal),
      {:agent_started, worker, terminal}
    )
  end

  defp settle(state, run, :find_child, {:ok, [terminal]}),
    do: settle(state, run, :attach_child, {:ok, terminal})

  defp settle(state, run, :find_child, {:ok, _}),
    do: fail_agent(state, run, "No single live terminal for the interrupted child launch.")

  defp settle(state, run, :launch_child, {:error, reason, :no_terminal}),
    do: fail_agent(state, run, reason)

  defp settle(state, run, :launch_child, {:error, reason}), do: fail_agent(state, run, reason)

  defp settle(state, run, :end_child, :ok),
    do: update_execution(state, run, &Execution.returned/1)

  defp settle(state, run, {:quiet_notice, terminal, attempt, previous}, :changed) do
    record = record(state, run)

    if match?(%{"terminal" => ^terminal, "quiet" => ^attempt}, Execution.top(record)),
      do: update_execution(state, run, &QuietAgent.track(&1, terminal, previous)),
      else: reconcile(state, run)
  end

  # No replay after an uncertain delivery: hc send has no idempotency key.
  defp settle(state, run, {:quiet_notice, _, _, _}, result) do
    if result != :ok,
      do: Logger.warning("Quiet-agent notice for #{run} was not confirmed: #{inspect(result)}")

    reconcile(state, run)
  end

  defp settle(state, run, {:notice, id}, :ok),
    do: update_execution(state, run, &Execution.drop_notice(&1, id))

  defp settle(state, run, kind, {:error, reason})
       when kind in [:find_child, :end_child] or elem(kind, 0) == :notice,
       do: retry_later(state, run, nil, reason)

  defp settle(state, run, :merge_gate, result), do: settle_merge(state, run, result)

  defp settle(state, run, {:records, action}, result) do
    record = record(state, run)
    effect = RecordsGate.effect(record)

    if effect == action or (action == :merge and effect == :verify) do
      settle_records(state, run, record, action, effect, result)
    else
      reconcile(state, run)
    end
  end

  defp settle(state, run, :prepare_closeout, {:ok, nil}),
    do: closeout_result(state, run, %{"outcome" => "merged"})

  defp settle(state, run, :prepare_closeout, {:ok, command}) do
    record = record(state, run)

    case save(state, run, MergeGate.installing(record, command)) do
      {:ok, state} -> checkout_command(state, run, {:install, command}, &Closeout.install/5)
      {:error, reason} -> retry_later(state, run, nil, reason)
    end
  end

  defp settle(state, run, {:install, command}, :ok),
    do: closeout_result(state, run, %{"outcome" => "merged", "after_merge" => [command]})

  defp settle(state, run, {:correction, command}, result),
    do: correction_result(state, run, command, result)

  defp settle(state, run, kind, {:error, reason})
       when kind == :prepare_closeout or elem(kind, 0) == :install,
       do: closeout_failed(state, run, reason)

  defp settle(state, run, _job, {:error, reason}), do: reconcile(state, run, reason)

  defp settle_records(state, run, _record, :snapshot, _, {:ok, pin, paths}) do
    owners = paths |> Enum.map(&Records.owner/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    excluded = open_tickets(state, run)

    update_execution(state, run, fn record ->
      if Enum.any?(owners, &(&1 in excluded)),
        do: RecordsGate.clean(record, "A snapshotted ticket now has an open build."),
        else: RecordsGate.snapshot_saved(record, pin, owners)
    end)
  end

  defp settle_records(state, run, _, :snapshot, _, :empty),
    do: update_execution(state, run, &RecordsGate.clean/1)

  defp settle_records(state, run, _, :publish, _, {:ok, target}) do
    if records_busy?(state, run) do
      update_execution(
        state,
        run,
        &RecordsGate.clean(&1, "A snapshotted ticket now has an open build.")
      )
    else
      content = %{"pull" => target["url"], "commit" => target["commit"], "records" => true}
      frame = %{"type" => "ask", "kind" => "merge", "run" => run, "content" => content}
      merge_request(state, run, frame, %{records_target: target})
    end
  end

  defp settle_records(state, run, _, action, _, {:merged, _, oid})
       when action in [:merge, :verify],
       do: update_execution(state, run, &RecordsGate.verified(&1, oid))

  defp settle_records(state, run, _, :merge, :verify, _), do: reconcile(state, run)

  defp settle_records(state, run, _, :sync, _, result),
    do: update_execution(state, run, &RecordsGate.synced(&1, result))

  defp settle_records(state, run, record, :cleanup, _, problems) do
    gate = RecordsGate.gate(record)
    problems = if is_list(problems), do: problems, else: [inspect(problems)]
    notes = Enum.reject([gate["reason"] | problems], &is_nil/1)

    observation =
      cond do
        notes != [] -> {:records_problem, Enum.join(notes, " ")}
        gate["merged"] -> {:records_saved, gate["merged"]}
        true -> nil
      end

    update_execution(state, run, &RecordsGate.complete/1, observation)
  end

  defp settle_records(state, run, _, _, _, {:error, reason}),
    do: update_execution(state, run, &RecordsGate.clean(&1, reason_text(reason)))

  defp reason_text(reason) when is_binary(reason),
    do: if(String.valid?(reason), do: reason, else: inspect(reason))

  defp reason_text(reason), do: inspect(reason)

  defp settle_merge(state, run, result) do
    case record(state, run) do
      %{"merge" => _, "status" => "stopping"} ->
        case result do
          {:merged, pin, oid} -> update_execution(state, run, &MergeGate.verified(&1, pin, oid))
          {:verify_later, reason} -> retry_later(state, run, nil, reason)
          _ -> update_execution(state, run, &MergeGate.clear/1)
        end

      %{"merge" => gate, "status" => "working"} ->
        case result do
          {:ask, target, checks} ->
            ask_merge(state, run, target, checks)

          :done ->
            finish_done(state, run, gate)

          {:merged, pin, oid} ->
            update_execution(state, run, &MergeGate.verified(&1, pin, oid))

          :defer ->
            reconcile(state, run)

          {:verify_later, reason} ->
            retry_later(state, run, nil, reason)

          {:conflict, reason} ->
            update_execution(state, run, &MergeGate.conflict(&1, state.factory, reason))

          {:error, reason} ->
            merge_problem(state, run, reason)
        end

      _ ->
        reconcile(state, run)
    end
  end

  defp merge_problem(state, run, reason),
    do: update_execution(state, run, &MergeGate.fail(&1, reason), {:merge_problem, reason})

  defp ask_merge(state, run, target, checks) do
    content = %{"pull" => target["url"], "commit" => target["commit"]}

    content = if checks != [], do: Map.put(content, "checks", checks), else: content

    frame = %{"type" => "ask", "kind" => "merge", "run" => run, "content" => content}

    merge_request(state, run, frame, %{merge_target: target})
  end

  defp finish_done(state, run, gate) do
    frame = %{"type" => "finish", "run" => run, "outcome" => "done", "summary" => gate["summary"]}
    merge_request(state, run, frame, %{unmerged_commits?: false, open_pull_request?: false})
  end

  defp closeout_failed(state, run, reason),
    do: closeout_result(state, run, %{"outcome" => "failed", "summary" => reason})

  defp closeout_result(state, run, result) do
    case save(state, run, MergeGate.close(record(state, run), result)) do
      {:ok, state} -> reconcile(state, run)
      {:error, reason} -> retry_later(state, run, {:closeout_result, result}, reason)
    end
  end

  defp correction_result(state, run, command, result) do
    record = record(state, run)

    next =
      case result do
        :ok -> MergeGate.correction_passed(record, command)
        {:error, message, output} -> MergeGate.correction_failed(record, command, message, output)
        {:error, _} -> MergeGate.correction_failed(record, command, @unknown_correction, "")
      end

    case save(state, run, next) do
      {:ok, state} -> reconcile(state, run)
      {:error, reason} -> retry_later(state, run, {:correction_result, command, result}, reason)
    end
  end

  defp checkout_command(state, run, {_, command} = kind, execute) do
    record = record(state, run)
    checkout = Path.expand(record["execution"]["offer"]["checkout"])
    oid = RecordsGate.gate(record)["advanced"] || record["merge"]["merge_commit"]
    session = self()

    job(state, run, kind, fn ->
      :global.trans(
        {{Closeout, checkout}, self()},
        fn ->
          if Process.alive?(session),
            do:
              execute.(
                state.runner,
                checkout,
                Runs.base_branch(record["workspace"]),
                oid,
                command
              ),
            else: {:error, "Foreman ended before the command started."}
        end,
        [node()]
      )
    end)
  end

  defp merge_request(state, run, frame, context) do
    case Session.workspace_request(state, frame, context) do
      {state, :ok} -> state
      {state, {:error, %{operation: :write}}} -> state
      {state, {:error, reason}} -> retry_later(state, run, nil, reason)
    end
  end

  defp reconcile(state, run, summary \\ "Foreman could not complete the interrupted start.") do
    record = record(state, run)

    if Map.has_key?(state.jobs, run) or pending_closeout?(record) do
      state
    else
      case {MergeGate.effect(record), record && Connect.workspace_recovery(record)} do
        {action, _} when not is_nil(action) ->
          reconcile_merge(state, run, record, action)

        {_, action} when action in [:interrupt_start, :end_workspace] ->
          case record do
            %{"workspace" => %{"terminals" => [_ | _] = terminals}} ->
              job(state, run, {:cleanup, summary}, fn ->
                with {:ok, extra} <- child_attempt_if_launching(state, record),
                     :ok <-
                       Runner.end_terminals(
                         state.runner,
                         Enum.uniq(extra ++ Enum.reverse(terminals)),
                         state.cwd
                       ) do
                  cleanup_merged_workspace(state.runner, record)
                end
              end)

            %{"launch" => launch} ->
              job(state, run, {:cleanup, summary}, fn ->
                terminal? =
                  launch["terminal_requested"] == true and not match?({_, false}, summary)

                Runner.rollback(state.runner, launch, terminal?)
              end)

            %{"status" => "finished"} ->
              state

            _ ->
              complete(state, run, summary)
          end

        _ ->
          reconcile_execution(state, run, record)
      end
    end
  end

  defp prepare_closeout(state, run, record) do
    checkout = Path.expand(record["execution"]["offer"]["checkout"])

    job(state, run, :prepare_closeout, fn ->
      Closeout.declaration(state.runner, checkout, record["merge"]["merge_commit"])
    end)
  end

  defp reconcile_records(state, run, record) do
    session = self()
    action = RecordsGate.effect(record)
    excluded = open_tickets(state, run)

    job(state, run, {:records, action}, fn ->
      case action do
        :snapshot ->
          Records.snapshot(state.runner, record, excluded)

        :publish ->
          Records.publish(state.runner, record)

        action when action in [:merge, :verify] ->
          Records.merge(state.runner, record, action, state.retry_interval, fn ->
            GenServer.call(session, {:permit_records_merge, run}, :infinity)
          end)

        :sync ->
          %{checkout: checkout} = Records.workspace(record)

          :global.trans(
            {{Closeout, checkout}, self()},
            fn ->
              RecordsCheckout.sync(state.runner, record, excluded)
            end,
            [node()]
          )

        :cleanup ->
          Records.cleanup(state.runner, record)
      end
    end)
  end

  defp schedule_records_timeout(record) do
    case RecordsGate.gate(record) do
      %{"phase" => "waiting", "ask" => ask, "deadline" => deadline} ->
        Process.send_after(
          self(),
          {:records_timeout, record["run"], ask},
          max(0, deadline - System.system_time(:millisecond))
        )

      _ ->
        :ok
    end
  end

  defp open_tickets(state, run) do
    checkout = record(state, run)["execution"]["offer"]["checkout"]

    for {id, other} <- state.conversation.runs,
        id != run,
        other["status"] != "finished",
        other_checkout =
          other["execution"]["offer"]["checkout"] || other["launch"]["checkout"] || checkout,
        Path.expand(other_checkout) == Path.expand(checkout),
        do: other["ticket"]
  end

  defp records_busy?(state, run) do
    excluded = open_tickets(state, run)
    Enum.any?(RecordsGate.gate(record(state, run))["owners"] || [], &(&1 in excluded))
  end

  defp pending_closeout?(%{"merge" => _, "status" => status} = record) when status != "finished",
    do: Connect.finish_pending?(record)

  defp pending_closeout?(_), do: false

  defp reconcile_merge(%{phase: :ready} = state, run, record, :prepare_closeout) do
    case RecordsGate.gate(record) do
      nil ->
        if record["status"] == "working",
          do: update_execution(state, run, &RecordsGate.begin/1),
          else: prepare_closeout(state, run, record)

      %{"phase" => "complete"} ->
        prepare_closeout(state, run, record)

      %{"phase" => "waiting"} ->
        schedule_records_timeout(record)
        state

      _ ->
        reconcile_records(state, run, record)
    end
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :interrupted_install) do
    command = inspect(record["merge"]["install"])

    closeout_failed(
      state,
      run,
      "Install #{command} was interrupted. Its result is unknown; Foreman did not retry it."
    )
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :correct_closeout) do
    case MergeGate.correction_command(record) do
      nil ->
        closeout_result(state, run, record["merge"]["result"])

      command ->
        case save(state, run, MergeGate.run_correction(record)) do
          {:ok, state} ->
            checkout_command(state, run, {:correction, command}, &Closeout.correct/5)

          {:error, reason} ->
            retry_later(state, run, nil, reason)
        end
    end
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :interrupted_correction) do
    correction_result(
      state,
      run,
      MergeGate.correction_command(record),
      {:error, @unknown_correction, ""}
    )
  end

  defp reconcile_merge(
         %{phase: :ready} = state,
         run,
         %{"status" => "stopping"} = record,
         :report_closeout
       ) do
    Session.observe(state, {:merge_problem, record["merge"]["result"]["summary"]}, run)
    update_execution(state, run, &MergeGate.settle_report/1)
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :report_closeout) do
    content = %{
      "title" => "A step after the merge could not be finished",
      "text" => record["merge"]["result"]["summary"]
    }

    frame = %{"type" => "ask", "kind" => "question", "run" => run, "content" => content}
    merge_request(state, run, frame, %{closeout_report?: true})
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :finish_closeout) do
    gate = record["merge"]

    frame = %{
      "type" => "finish",
      "run" => run,
      "commit" => gate["pin"],
      "summary" => gate["summary"]
    }

    merge_request(state, run, Map.merge(frame, gate["result"]), %{})
  end

  defp reconcile_merge(state, _run, _record, :blocked_closeout), do: state

  defp reconcile_merge(%{phase: :ready} = state, run, record, action) do
    session = self()
    workspace = record["workspace"]
    branches = {workspace["branch"], Runs.base_branch(workspace)}
    target = record["merge"]["target"]
    delay = state.retry_interval

    cmd = fn
      "gh", ["api" | _] = args ->
        Runner.run(state.runner, workspace["worktree"], "gh", args, fn timeout ->
          {:verify_later,
           "#{timeout} The merge result is unknown; checking GitHub without another write."}
        end)

      program, args ->
        Runner.run(state.runner, workspace["worktree"], program, args)
    end

    job(state, run, :merge_gate, fn ->
      result =
        case action do
          :discover_pull ->
            case MergeGate.approval_target(record) do
              nil -> PullRequest.discover(cmd, workspace)
              previous -> PullRequest.resume(cmd, workspace, previous, delay)
            end

          :check_answer ->
            PullRequest.check(
              cmd,
              branches,
              target,
              record["last_outcome"],
              delay,
              fn ->
                GenServer.call(session, {:permit_merge, run}, :infinity)
              end
            )

          :verify_dispatch ->
            PullRequest.verify(cmd, branches, target, delay)
        end

      sent_back_head = record["execution"]["sent_back_head"]

      case result do
        {:ask, %{"commit" => ^sent_back_head}} ->
          {:error, "The pull request is still at the sent-back head."}

        {:ask, %{"commit" => pin} = target} ->
          checks = record["merge"]["checks"] || []
          check = &Runner.shell(state.runner, workspace["worktree"], &1, 15 * 60_000)

          report = fn command, status ->
            send(
              session,
              {:final_check, run, self(), command, status, System.monotonic_time(:millisecond)}
            )
          end

          with :ok <- PullRequest.run_checks(cmd, workspace, pin, checks, check, report) do
            {:ask, target, checks}
          end

        _ ->
          result
      end
    end)
  end

  defp reconcile_merge(state, _run, _record, _action), do: state

  defp cleanup_merged_workspace(
         opts,
         %{
           "status" => "finished",
           "last_outcome" => %{"outcome" => outcome, "commit" => pin},
           "execution" => _
         } = record
       )
       when outcome in ~w(merged failed) and is_binary(pin),
       do: {:merged_workspace, MergedWorkspace.remove(opts, record)}

  defp cleanup_merged_workspace(_opts, _record), do: :ok

  defp child_attempt_if_launching(state, record) do
    if Execution.child_effect(record) == :find_child,
      do: Runner.child_attempt(state.runner, state.cwd, record),
      else: {:ok, []}
  end

  defp reconcile_execution(state, run, record) do
    case Execution.child_effect(record) do
      :launch_child ->
        case save(state, run, Execution.launching(record)) do
          {:ok, state} ->
            job(state, run, :launch_child, fn ->
              Runner.launch_child(state.runner, state.factory, record)
            end)

          {:error, reason} ->
            retry_later(state, run, nil, reason)
        end

      :find_child ->
        job(state, run, :find_child, fn ->
          Runner.child_attempt(state.runner, state.cwd, record)
        end)

      :end_child ->
        job(state, run, :end_child, fn ->
          Runner.end_terminals(state.runner, [Execution.top(record)["terminal"]], state.cwd)
        end)

      nil ->
        deliver_notice(state, run, record)
    end
  end

  defp deliver_notice(state, run, record) do
    case Execution.pending_notice(record) do
      nil ->
        state

      %{"id" => id} = notice ->
        case save(state, run, Execution.mark_notice(record, id)) do
          {:ok, state} ->
            job(state, run, {:notice, id}, fn ->
              Runner.deliver(state.runner, state.cwd, notice)
            end)

          {:error, reason} ->
            retry_later(state, run, nil, reason)
        end
    end
  end

  defp update_execution(state, run, change, observation \\ nil) do
    case save(state, run, change.(record(state, run))) do
      {:ok, state} ->
        if observation, do: Session.observe(state, observation, run)
        reconcile(state, run)

      {:error, reason} ->
        retry_later(state, run, nil, reason)
    end
  end

  defp fail_agent(state, run, reason) do
    case record(state, run)["status"] do
      status when status in ~w(stopping finished) ->
        reconcile(state, run)

      _ ->
        frame = %{"type" => "finish", "run" => run, "outcome" => "failed", "summary" => reason}

        case Session.workspace_request(state, frame, %{}) do
          {state, :ok} ->
            state

          {state, {:error, issue}} ->
            if record(state, run)["status"] == "finished",
              do: state,
              else: retry_later(state, run, nil, issue)
        end
    end
  end

  defp complete(state, run, summary, observation \\ nil) do
    case record(state, run) do
      %{"status" => "finished"} = record ->
        case save(state, run, Connect.clear_terminals(record)) do
          {:ok, state} ->
            if observation, do: Session.observe(state, observation, run)
            state

          {:error, reason} ->
            retry_later(state, run, summary, reason)
        end

      %{"status" => status} = record when status in ~w(offered stopping) ->
        {outcome, message} =
          cond do
            Connect.claim_refused?(record) ->
              {"failed", "Docket refused the first progress frame."}

            status == "offered" ->
              {"failed", if(is_tuple(summary), do: elem(summary, 0), else: summary)}

            true ->
              {"stopped", "Run stopped."}
          end

        frame = %{"type" => "finish", "run" => run, "outcome" => outcome, "summary" => message}

        case Session.workspace_request(state, frame, %{workspace_ended?: true}) do
          {state, :ok} ->
            state

          {state, {:error, reason}} ->
            if record(state, run)["status"] == "finished",
              do: state,
              else: retry_later(state, run, summary, reason)
        end
    end
  end

  defp job(state, run, kind, work) do
    session = self()
    key = {state.folder, run}

    # An old job may still be in an OS call after the session dies. Drain it
    # before a replacement session rolls back the saved intent. A job that
    # has not acquired the lock yet must not start work for a dead session.
    {pid, ref} =
      spawn_monitor(fn ->
        result =
          :global.trans(
            {key, self()},
            fn ->
              if Process.alive?(session), do: work.(), else: {:error, "Session ended."}
            end,
            [node()]
          )

        send(session, {:run_job, run, self(), result})
      end)

    put_in(state.jobs[run], {pid, ref, kind})
  end

  defp retry_later(state, run, summary, reason) do
    if Session.observe(state, {:workspace_retry, reason}, run) != {:ok, :ok} do
      Logger.warning(
        "Foreman could not reconcile run #{inspect(run)}: #{inspect(reason)}; will retry"
      )
    end

    Process.send_after(self(), {:retry_workspace, run, summary}, state.retry_interval)
    put_in(state.jobs[run], :retry)
  end

  defp drop(state, run), do: update_in(state.jobs, &Map.delete(&1, run))
  defp record(state, run), do: state.conversation.runs[run]

  defp save(state, run, record) do
    with :ok <- Runs.put(state.folder, record) do
      state = put_in(state.conversation.runs[run], record)
      {:ok, forget_quiet(state, run)}
    end
  end
end
