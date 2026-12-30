defmodule Foreman.Connect.RunJobs do
  @moduledoc false

  alias Foreman.{Connect, Runs}

  alias Foreman.Connect.{
    Closeout,
    Execution,
    MergeGate,
    MergedWorkspace,
    PullRequest,
    Runner,
    Session
  }

  require Logger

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
          do: {run, Enum.map(entries, & &1["terminal"])}

    case candidates do
      [] ->
        schedule_agent_check(state)
        state

      _ ->
        session = self()

        probe =
          spawn_monitor(fn ->
            for {run, terminals} <- candidates, Process.alive?(session) do
              case probe_run(state.runner, state.cwd, terminals) do
                nil ->
                  :ok

                {result, terminal} ->
                  send(session, {:agent_lookup, self(), run, terminal, result})
              end
            end
          end)

        %{state | agent_probe: probe}
    end
  end

  # A live sibling must not reset the warning while another lookup still times out.
  defp probe_run(runner, cwd, terminals) do
    Enum.reduce_while(terminals, nil, fn terminal, result ->
      case {Runner.terminal_status(runner, cwd, terminal), result} do
        {:ended, _} -> {:halt, {:ended, terminal}}
        {:timeout, {:timeout, _}} -> {:cont, result}
        {:timeout, _} -> {:cont, {:timeout, terminal}}
        {:live, nil} -> {:cont, {:live, terminal}}
        _ -> {:cont, result}
      end
    end)
  end

  def agent_lookup(state, run, terminal, result) do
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
        reconcile(state, run)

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

  def result(state, run, pid, result) do
    case state.jobs[run] do
      {^pid, ref, kind} ->
        Process.demonitor(ref, [:flush])
        settle(drop(state, run), run, kind, result)

      _ ->
        state
    end
  end

  def down(state, ref, reason) do
    case Enum.find(state.jobs, fn {_, job} -> match?({_, ^ref, _}, job) end) do
      {run, {_, _, kind}} ->
        state = drop(state, run)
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

  defp settle(state, run, {:launch, offer}, {:ok, workspace, stage}) do
    case record(state, run) do
      %{"status" => "offered"} ->
        frame = %{
          "type" => "progress",
          "run" => run,
          "stage" => stage,
          "note" => "Agent started."
        }

        case Session.workspace_request(state, frame, %{started_workspace: workspace, offer: offer}) do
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

  defp settle(state, run, kind, {:ok, terminal}) when kind in [:launch_child, :attach_child],
    do:
      update_execution(state, run, &Execution.attached(&1, terminal), {:child_started, terminal})

  defp settle(state, run, :find_child, {:ok, [terminal]}),
    do: settle(state, run, :attach_child, {:ok, terminal})

  defp settle(state, run, :find_child, {:ok, _}),
    do: fail_agent(state, run, "No single live terminal for the interrupted child launch.")

  defp settle(state, run, :launch_child, {:error, reason, :no_terminal}),
    do: fail_agent(state, run, reason)

  defp settle(state, run, :launch_child, {:error, reason}), do: fail_agent(state, run, reason)

  defp settle(state, run, :end_child, :ok),
    do: update_execution(state, run, &Execution.returned/1)

  defp settle(state, run, {:notice, id}, :ok),
    do: update_execution(state, run, &Execution.drop_notice(&1, id))

  defp settle(state, run, kind, {:error, reason})
       when kind in [:find_child, :end_child] or elem(kind, 0) == :notice,
       do: retry_later(state, run, nil, reason)

  defp settle(state, run, :merge_gate, result), do: settle_merge(state, run, result)

  defp settle(state, run, :prepare_closeout, {:ok, nil}),
    do: closeout_result(state, run, %{"outcome" => "merged"})

  defp settle(state, run, :prepare_closeout, {:ok, command}) do
    record = record(state, run)
    checkout = Path.expand(record["execution"]["offer"]["checkout"])
    oid = record["merge"]["merge_commit"]
    session = self()

    case save(state, run, MergeGate.installing(record, command)) do
      {:ok, state} ->
        job(state, run, {:install, command}, fn ->
          :global.trans(
            {{Closeout, checkout}, self()},
            fn ->
              if Process.alive?(session),
                do: Closeout.install(state.runner, checkout, oid, command),
                else: {:error, "Foreman ended before install."}
            end,
            [node()]
          )
        end)

      {:error, reason} ->
        retry_later(state, run, nil, reason)
    end
  end

  defp settle(state, run, {:install, command}, :ok),
    do: closeout_result(state, run, %{"outcome" => "merged", "after_merge" => [command]})

  defp settle(state, run, kind, {:error, reason})
       when kind == :prepare_closeout or elem(kind, 0) == :install,
       do: closeout_failed(state, run, reason)

  defp settle(state, run, _job, {:error, reason}), do: reconcile(state, run, reason)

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
    content = if checks == [], do: content, else: Map.put(content, "checks", checks)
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

  defp merge_request(state, run, frame, context) do
    case Session.workspace_request(state, frame, context) do
      {state, :ok} -> state
      {state, {:error, %{operation: :write}}} -> state
      {state, {:error, reason}} -> retry_later(state, run, nil, reason)
    end
  end

  defp reconcile(state, run, summary \\ "Foreman could not complete the interrupted start.") do
    if Map.has_key?(state.jobs, run) do
      state
    else
      record = record(state, run)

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

  defp reconcile_merge(%{phase: :ready} = state, run, record, :prepare_closeout) do
    checkout = Path.expand(record["execution"]["offer"]["checkout"])

    job(state, run, :prepare_closeout, fn ->
      Closeout.declaration(state.runner, checkout, record["merge"]["merge_commit"])
    end)
  end

  defp reconcile_merge(%{phase: :ready} = state, run, record, :interrupted_install) do
    command = inspect(record["merge"]["install"])

    closeout_failed(
      state,
      run,
      "Install #{command} was interrupted. Its result is unknown; Foreman did not retry it."
    )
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

  defp reconcile_merge(%{phase: :ready} = state, run, record, action) do
    session = self()
    workspace = record["workspace"]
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
              workspace["branch"],
              target,
              record["last_outcome"],
              delay,
              fn ->
                GenServer.call(session, {:permit_merge, run}, :infinity)
              end
            )

          :verify_dispatch ->
            PullRequest.verify(cmd, workspace["branch"], target, delay)
        end

      sent_back_head = record["execution"]["sent_back_head"]

      case result do
        {:ask, %{"commit" => ^sent_back_head}} ->
          {:error, "The pull request is still at the sent-back head."}

        {:ask, %{"commit" => pin} = target} ->
          checks = record["merge"]["checks"] || []
          check = &Runner.shell(state.runner, workspace["worktree"], &1, 15 * 60_000)

          with :ok <- PullRequest.run_checks(cmd, workspace, pin, checks, check) do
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
      {:ok, put_in(state.conversation.runs[run], record)}
    end
  end
end
