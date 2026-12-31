defmodule Foreman.Connect.Session do
  @moduledoc """
  Owns one Docket child and a single-writer run folder. Nothing starts this
  session automatically.

  Pass `:runs_folder`, `:factory` (loaded with `Foreman.FactorySpec.load/1`),
  and the child's `:cwd`. Keep `.frame-id` with the run files: it records the
  highest frame ID reserved even after that frame leaves the outbox.

  `:command` defaults to `{"docket", ["connect"]}` and `:transport` to the port
  adapter. `:handler` is `{module, argument}`; without one, new offers are
  declined. The handler runs in this process and must not call it synchronously.
  Pass `:runner` (a keyword list) to accept offers and run them through Git and
  Herdr instead of asking the handler for a decision. `runner: []` uses real
  commands; `:agent_command` is the fallback `{program, argv}` for workers
  without a harness (Pi on Sol by default).

  Timing options are positive milliseconds: `:reconnect_delay` (250),
  `:reconnect_ceiling` (30,000), `:retry_interval` (5,000),
  `:agent_check_interval` (5,000), and `:agent_quiet_after` (30,000). The optional
  `:timer` follows `:erlang.start_timer/3`'s reference and message contract.
  Incoming lines are limited to 1 MiB, excluding the newline.
  """
  use GenServer

  alias Foreman.{Connect, Runs}

  alias Foreman.Connect.{
    Execution,
    FrameIds,
    MergeGate,
    PortTransport,
    QuietAgent,
    RunJobs,
    SessionLife
  }

  require Logger

  @line_limit 1_048_576

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, Keyword.take(opts, [:name]))

  @doc "Opens a session started with `defer_connection: true`."
  def connect(session), do: GenServer.cast(session, :connect)

  @doc """
  Sends `{:send, :agent | :foreman, frame}` on a greeted connection. Omit the
  frame ID; the session assigns it. Ask IDs and `Connect.step/3` context facts
  still come from the caller.

  Returns `{:ok, id}` once saved and written, not once acknowledged, or
  `{:error, %{code: code, message: sentence}}`. A write error with `queued?: true`
  and `id` means it was saved and will be replayed; do not resubmit it.
  """
  def request(session, event, context \\ %{}),
    do: GenServer.call(session, {:request, event, context}, :infinity)

  @doc "Saves the worktree, pinned base commit, branch, and complete list of terminals for a run."
  def record_workspace(session, run, workspace),
    do: GenServer.call(session, {:record_workspace, run, workspace})

  @doc "Finds the live run that explicitly owns this Herdr address."
  def run_for_terminal(session, terminal),
    do: GenServer.call(session, {:run_for_terminal, terminal})

  @doc false
  def root_done(session, terminal, summary, checks \\ []),
    do: GenServer.call(session, {:root_done, terminal, summary, checks}, :infinity)

  @doc false
  def lead_message(session, terminal, action),
    do: GenServer.call(session, {:lead_message, terminal, action}, :infinity)

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)
    ceiling = milliseconds(opts, :reconnect_ceiling, 30_000)
    delay = min(milliseconds(opts, :reconnect_delay, 250), ceiling)

    state = %{
      folder: opts |> Keyword.fetch!(:runs_folder) |> Path.expand(),
      factory: Keyword.fetch!(opts, :factory),
      transport: Keyword.get(opts, :transport, PortTransport),
      command: Keyword.get(opts, :command, {"docket", ["connect"]}),
      cwd: opts |> Keyword.fetch!(:cwd) |> Path.expand(),
      timer: Keyword.get(opts, :timer, &:erlang.start_timer/3),
      handler: Keyword.get(opts, :handler),
      runner: Keyword.get(opts, :runner),
      jobs: %{},
      final_checks: %{},
      initial_delay: delay,
      delay: delay,
      ceiling: ceiling,
      retry_interval: milliseconds(opts, :retry_interval, 5_000),
      agent_check_interval: milliseconds(opts, :agent_check_interval, 5_000),
      agent_probe: nil,
      agent_lookup_timeouts: MapSet.new(),
      agent_quiet_after: milliseconds(opts, :agent_quiet_after, 30_000),
      agent_quiet: %{},
      reconnect: nil,
      retry: nil,
      phase: SessionLife.__fsm__(:initial),
      child: nil,
      conversation: nil,
      fragment: {0, []},
      line_number: 0
    }

    RunJobs.schedule_agent_check(state)
    if opts[:defer_connection], do: {:ok, state}, else: {:ok, open(state)}
  end

  @impl true
  def handle_cast(:connect, %{conversation: nil, reconnect: nil} = state),
    do: {:noreply, open(state)}

  def handle_cast(:connect, state), do: {:noreply, state}

  @impl true
  def handle_call({:run_for_terminal, terminal}, _from, state) do
    {:reply, terminal_run(state, terminal), state}
  end

  def handle_call({:lead_message, terminal, action}, _from, state) do
    with {:ok, %{"run" => run}} <- terminal_run(state, terminal),
         %{"status" => status} = record when status in ~w(working waiting) <- runs(state)[run],
         {:ok, next, sentence} <- Execution.lead_message(record, terminal, action),
         next = QuietAgent.track(next, terminal, nil),
         :ok <- Runs.put(state.folder, next) do
      state = put_in(state.conversation.runs[run], next)
      {:reply, {:ok, sentence}, RunJobs.committed(state, [{:persist, next}], [])}
    else
      {:error, %{message: sentence}} -> {:reply, {:error, sentence}, state}
      {:error, sentence} when is_binary(sentence) -> {:reply, {:error, sentence}, state}
      {:error, _} -> {:reply, {:error, "Foreman could not save the message."}, state}
      _ -> {:reply, {:error, "This run is no longer working."}, state}
    end
  end

  def handle_call({:permit_terminal, run}, {pid, _}, state),
    do: RunJobs.permit_terminal(state, run, pid)

  def handle_call({:permit_merge, run}, {pid, _}, state),
    do: RunJobs.permit_merge(state, run, pid)

  def handle_call({:permit_records_merge, run}, {pid, _}, state),
    do: RunJobs.permit_records_merge(state, run, pid)

  def handle_call({:root_done, terminal, summary, checks}, _from, %{phase: :ready} = state)
      when is_binary(summary) and summary != "" do
    with {:ok, %{"runner_root" => true, "run" => run}} <- terminal_run(state, terminal),
         {:ok, id} <- allocate_id(state),
         {:ok, record} <-
           MergeGate.begin(runs(state)[run], state.factory, terminal, id, summary, checks),
         record = QuietAgent.track(record, terminal, nil),
         :ok <- Runs.put(state.folder, record) do
      state = put_in(state.conversation.runs[run], record)
      state = RunJobs.committed(state, [{:persist, record}], [])

      {:reply,
       {:ok, "Foreman is checking the branch. Wait for its notice or for the run to finish."},
       state}
    else
      {:error, message} when is_binary(message) -> {:reply, {:error, message}, state}
      {:error, %{message: message}} -> {:reply, {:error, message}, state}
      {:error, _} -> {:reply, {:error, "Foreman could not save the request to finish."}, state}
      _ -> {:reply, {:error, "Only the active root worker can finish the run."}, state}
    end
  end

  def handle_call({:root_done, _, _, _}, _from, state),
    do: {:reply, {:error, "Foreman cannot finish until Docket completes hello."}, state}

  def handle_call({:record_workspace, run, workspace}, _from, state) do
    records = runs(state)

    with %{"status" => status} = record
         when status != "finished" and not is_map_key(record, "execution") <- records[run],
         true <- Runs.valid_workspace?(workspace),
         false <- Enum.any?(workspace["terminals"], &(owners(Map.delete(records, run), &1) != [])) do
      next = Map.put(record, "workspace", workspace)

      case Runs.put(state.folder, next) do
        :ok -> {:reply, :ok, put_in(state.conversation.runs[run], next)}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    else
      _ -> {:reply, {:error, :invalid_workspace}, state}
    end
  end

  def handle_call({:request, event, context}, _from, state) do
    case SessionLife.step(state.phase, :request, nil) do
      {_, [send_request: nil]} ->
        {state, reply} = send_request(state, event, context)
        {:reply, reply, track_retries(state)}

      {:error, _} ->
        {:reply, {:error, issue(:unavailable, "Docket has not completed hello.")}, state}
    end
  end

  defp send_request(state, {:send, origin, frame}, context)
       when origin in [:agent, :foreman] and is_map(frame) and not is_map_key(frame, "id") and
              is_map(context) do
    with :ok <- check_terminal(state, frame["run"], context),
         {:ok, id} <- allocate_id(state),
         frame = Map.put(frame, "id", id),
         {:ok, {next, _, _} = result} <- step(state, {:send, origin, frame}, context) do
      case commit(state, result, nil, {frame, nil}) do
        {state, :ok} ->
          reply =
            if context[:stage_command?] &&
                 Execution.child_effect(next.runs[frame["run"]]) == :launch_child,
               do: {:ok, id, :starting_child},
               else: {:ok, id}

          {state, reply}

        {state, {:error, %{operation: :write} = problem}} ->
          {state, {:error, Map.merge(problem, %{id: id, queued?: true})}}

        failure ->
          failure
      end
    else
      {:error, _} = failure -> {state, failure}
    end
  end

  defp send_request(state, _event, _context),
    do: {state, {:error, issue(:invalid, "Supply a local request without a frame id.")}}

  defp check_terminal(state, run, %{terminal_workspace: {terminal, workspace}}) do
    case terminal_run(state, terminal) do
      {:ok, %{"run" => ^run, "workspace" => ^workspace}} -> :ok
      _ -> {:error, issue(:unknown_run, "This terminal does not belong to that run anymore.")}
    end
  end

  defp check_terminal(_state, _run, _context), do: :ok

  defp runs(%{conversation: nil}), do: %{}
  defp runs(state), do: state.conversation.runs

  defp terminal_run(state, terminal) do
    case owners(runs(state), terminal) do
      [record] ->
        identity = Map.take(record, ["run", "workspace"])

        identity =
          cond do
            Execution.child_terminal?(record, terminal) -> Map.put(identity, "child", true)
            state.runner && record["execution"] -> Map.put(identity, "runner_root", true)
            true -> identity
          end

        {:ok, identity}

      _ ->
        {:error, issue(:unknown_run, "This terminal does not belong to a run.")}
    end
  end

  defp owners(records, terminal) do
    for {_, %{"status" => status, "workspace" => %{"terminals" => terminals}} = record} <-
          records,
        status != "finished" and terminal in terminals,
        do: record
  end

  @impl true
  def handle_info({:timeout, ref, :reconnect}, %{reconnect: ref} = state)
      when is_reference(ref) do
    {:noreply, open(%{state | reconnect: nil})}
  end

  def handle_info({:timeout, ref, :retry}, %{retry: ref} = state) when is_reference(ref),
    do: {:noreply, transition(%{state | retry: nil}, :retry)}

  def handle_info({child, {:data, bytes}}, %{child: child} = state) when not is_nil(child) do
    {:noreply, receive_bytes(state, child, bytes)}
  end

  def handle_info({child, {:exit_status, _status}}, %{child: child} = state)
      when not is_nil(child),
      do: {:noreply, transition(state, :lost)}

  def handle_info({:EXIT, child, _reason}, %{child: child} = state) when not is_nil(child),
    do: {:noreply, transition(state, :lost)}

  def handle_info({:final_check, run, pid, command, status, at}, state),
    do: {:noreply, state |> RunJobs.final_check(run, pid, command, status, at) |> track_retries()}

  def handle_info({:timeout, timer, {:final_check_tick, run}}, state),
    do: {:noreply, state |> RunJobs.final_check_tick(run, timer) |> track_retries()}

  def handle_info({:run_job, run, pid, result}, state),
    do: {:noreply, state |> RunJobs.result(run, pid, result) |> track_retries()}

  def handle_info(:check_agents, state), do: {:noreply, RunJobs.check_agents(state)}

  def handle_info({:agent_lookup, pid, run, health, quiet}, %{agent_probe: {pid, _}} = state),
    do: {:noreply, state |> RunJobs.agent_lookup(run, health, quiet) |> track_retries()}

  def handle_info({:DOWN, ref, :process, pid, _reason}, %{agent_probe: {pid, ref}} = state) do
    RunJobs.schedule_agent_check(state)
    {:noreply, %{state | agent_probe: nil}}
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, state),
    do: {:noreply, state |> RunJobs.down(ref, reason) |> track_retries()}

  def handle_info({:retry_workspace, run, summary}, state),
    do: {:noreply, state |> RunJobs.retry(run, summary) |> track_retries()}

  def handle_info({:records_timeout, run, ask}, state),
    do: {:noreply, RunJobs.records_timeout(state, run, ask)}

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state), do: close(state)

  defp milliseconds(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value > 0 -> value
      _ -> raise ArgumentError, "#{key} must be positive milliseconds"
    end
  end

  defp open(state) do
    case Runs.resumable(state.folder) do
      {:ok, runs, problems, ended} ->
        Enum.each(problems, &notify(state, {:unreadable_run, &1}))

        reconnecting? = not is_nil(state.conversation)
        state = %{state | conversation: Connect.new(state.factory, runs, ended)}
        state = if reconnecting?, do: state, else: RunJobs.recover(state)

        case state.transport.open(state.command, state.cwd) do
          {:ok, child} ->
            transition(%{state | child: child}, :opened)

          {:error, reason} ->
            notify(
              state,
              problem(:unavailable, "Could not open the Docket child.", reason: reason)
            )

            transition(state, :lost)
        end

      {:error, reason} ->
        notify(state, problem(:unavailable, "Could not open the run store.", reason: reason))
        transition(state, :lost)
    end
  end

  defp receive_bytes(%{child: child} = state, child, bytes) when bytes != "" do
    case :binary.split(bytes, "\n") do
      [partial] ->
        %{state | fragment: append(state.fragment, partial)}

      [last, rest] ->
        line = finish_line(append(state.fragment, last))
        state = %{state | fragment: {0, []}, line_number: state.line_number + 1}
        state |> transition(:line, line) |> receive_bytes(child, rest)
    end
  end

  defp receive_bytes(state, _child, _bytes), do: state

  defp append(fragment, ""), do: fragment

  defp append({size, parts}, bytes) when size + byte_size(bytes) <= @line_limit,
    do: {size + byte_size(bytes), [:binary.copy(bytes) | parts]}

  defp append(_fragment, _bytes), do: :overlong

  defp finish_line(:overlong), do: {:overlong, @line_limit}
  defp finish_line({_size, parts}), do: parts |> Enum.reverse() |> IO.iodata_to_binary()

  defp transition(state, event, payload \\ nil) do
    {phase, [{effect, nil}]} = SessionLife.step(state.phase, event, nil)
    connection_effect(effect, %{state | phase: phase}, payload)
  end

  defp connection_effect(:send_hello, state, _payload), do: run_event(state, :hello)

  defp connection_effect(:read_greeting, state, line) do
    case step(state, line, %{}) do
      {:ok, {_, _, [{kind, _} | _]} = result} when kind in [:problem, :docket_diagnostic] ->
        state |> commit(result, line) |> elem(0)

      {:ok, {_, _, []} = result} ->
        case JSON.decode(line) do
          {:ok, %{"type" => "hello", "runs" => peer_runs}} ->
            case commit(state, result, line) do
              {state, :ok} ->
                state
                |> transition(:greeted)
                |> peer_stops(peer_runs)
                |> RunJobs.greeted()
                |> track_retries()

              {state, {:error, _}} ->
                state
            end

          _ ->
            unexpected_greeting(state, line)
        end

      {:ok, _run_effects} ->
        unexpected_greeting(state, line)

      {:error, _} ->
        state
    end
  end

  defp connection_effect(:receive_line, state, line),
    do: state |> run_event(line) |> track_retries()

  defp connection_effect(:retry_pending, state, _payload) do
    state.conversation.runs
    |> Enum.sort()
    |> Enum.flat_map(fn {_, record} -> Enum.map(record["outbox"], & &1["id"]) end)
    |> Enum.reduce_while(state, fn id, state ->
      case run_event(state, {:retry, id}) do
        %{child: nil} = state -> {:halt, state}
        state -> {:cont, state}
      end
    end)
    |> track_retries()
  end

  defp connection_effect(:reset_delay, state, _payload) do
    observe(state, :connected)
    %{state | delay: state.initial_delay}
  end

  defp connection_effect(:reconnect, state, _payload) do
    observe(state, :disconnected)
    close(state)
    cancel(state.retry)
    ref = state.timer.(state.delay, self(), :reconnect)

    %{
      state
      | child: nil,
        reconnect: ref,
        retry: nil,
        delay: min(state.delay * 2, state.ceiling),
        fragment: {0, []},
        line_number: 0
    }
  end

  defp peer_stops(%{runner: nil} = state, _peer_runs), do: state

  defp peer_stops(state, peer_runs) do
    Enum.reduce(peer_runs, state, fn
      %{"state" => "stopping", "run" => run}, acc -> run_event(acc, {:peer_stopping, run})
      _, acc -> acc
    end)
  end

  defp unexpected_greeting(state, line) do
    effect = problem(:invalid, "Docket must send hello before run frames.", line: line)
    notify(state, numbered(state, effect))
    state
  end

  defp track_retries(%{phase: phase} = state) when phase != :ready, do: state

  defp track_retries(state) do
    pending? = Enum.any?(state.conversation.runs, fn {_, run} -> run["outbox"] != [] end)

    case {pending?, state.retry} do
      {true, nil} ->
        %{state | retry: state.timer.(state.retry_interval, self(), :retry)}

      {false, ref} ->
        cancel(ref)
        %{state | retry: nil}

      {true, _ref} ->
        state
    end
  end

  defp cancel(nil), do: :ok
  defp cancel(ref), do: Process.cancel_timer(ref)

  defp run_event(state, event), do: state |> apply_event(event) |> elem(0)

  defp apply_event(state, event) do
    with {:ok, result} <- step(state, event, %{}),
         {:ok, result} <- decide_offer(state, event, result) do
      commit(state, result, event)
    else
      {:error, _problem} = error -> {state, error}
    end
  end

  # Preview the pure result to consult the handler only for a genuinely new,
  # valid offer. :offer is a decision; :start is the saved, committed effect.
  defp decide_offer(state, line, {_, _, effects} = result) do
    case List.keyfind(effects, :start, 0) do
      {:start, offer} -> decide_start(state, line, result, offer)
      nil -> {:ok, result}
    end
  end

  defp decide_start(state, line, result, %{"ticket" => ticket} = offer) do
    live? =
      Enum.any?(runs(state), fn {_, run} ->
        run["ticket"] == ticket and run["status"] != "finished"
      end)

    cond do
      live? ->
        decline(state, line, "stopped", "Foreman already has a live run for #{ticket}.")

      is_list(state.runner) ->
        {:ok, result}

      true ->
        case notify(state, {:offer, offer}) do
          {:ok, :accept} -> {:ok, result}
          {:ok, _} -> decline(state, line, "failed", "No Foreman handler accepted the run.")
          :error -> {:error, issue(:unavailable, "The offer handler failed.")}
        end
    end
  end

  defp decline(state, line, outcome, summary) do
    with {:ok, id} <- allocate_id(state) do
      step(state, line, %{decline: %{id: id, outcome: outcome, summary: summary}})
    end
  end

  defp allocate_id(state) do
    case FrameIds.next(state.folder) do
      {:ok, _id} = success ->
        success

      {:error, reason} ->
        problem =
          issue(:unavailable, "Could not reserve a frame id.",
            operation: :reserve_id,
            reason: reason
          )

        notify(state, {:problem, problem})
        {:error, problem}
    end
  end

  defp step(state, event, context) do
    context =
      if incoming_line?(event),
        do: Map.put(context, :line_number, state.line_number),
        else: context

    {:ok, Connect.step(state.conversation, event, context)}
  rescue
    error ->
      problem =
        problem(:unavailable, "Could not process the Docket event.",
          reason: Exception.message(error)
        )

      if observe(state, problem) == {:ok, nil} do
        Logger.error("Docket conversation step raised #{inspect(error.__struct__)}")
      end

      {:error, issue(:unavailable, "Could not process the Docket event.")}
  end

  defp commit(state, {next, lines, effects}, event, outgoing \\ nil) do
    effects = if incoming_line?(event), do: Enum.map(effects, &numbered(state, &1)), else: effects
    {writes, remaining} = Enum.split_with(effects, &match?({:persist, _}, &1))

    case persist(state.folder, writes) do
      :ok ->
        state = %{state | conversation: next}

        send_now? = event != :workspace or state.phase == :ready
        written = if send_now?, do: write(state, lines), else: :ok
        run = if outgoing, do: elem(outgoing, 0)["run"]

        Enum.each(remaining, fn effect ->
          if effect != :close_connection, do: notify(state, effect, run)
        end)

        if outgoing && lines != [] && not List.keymember?(remaining, :problem, 0) do
          {frame, observation} = outgoing

          observe(
            state,
            observation || {:outgoing, frame, nil, send_now? and written == :ok},
            run
          )
        end

        state =
          if :close_connection in remaining or written != :ok,
            do: transition(state, :lost),
            else: state

        state = RunJobs.committed(state, writes, remaining)

        case {written, List.keyfind(remaining, :problem, 0)} do
          {{:error, _} = failure, _} -> {state, failure}
          {:ok, {:problem, issue}} -> {state, {:error, issue}}
          {:ok, nil} -> {state, :ok}
        end

      {:error, run, reason} ->
        {:problem, issue} =
          problem(:unavailable, "Could not save the run.",
            operation: :persist,
            run: run,
            reason: reason
          )

        notify(state, {:problem, issue})
        {state, {:error, issue}}
    end
  end

  @doc false
  def workspace_request(state, frame, context) do
    with {:ok, id} <- allocate_id(state),
         frame <- workspace_frame(frame, id, context),
         {:ok, result} <- step(state, {:send, :foreman, frame}, context) do
      commit(state, result, :workspace, {frame, context[:observation]})
    else
      {:error, _} = failure -> {state, failure}
    end
  end

  defp workspace_frame(frame, id, context)
       when is_map_key(context, :merge_target) or is_map_key(context, :records_target) or
              is_map_key(context, :closeout_report?) or is_map_key(context, :quiet_ask),
       do: Map.merge(frame, %{"id" => id, "ask" => id})

  defp workspace_frame(frame, id, _context), do: Map.put(frame, "id", id)

  defp persist(folder, writes) do
    Enum.reduce_while(writes, :ok, fn {:persist, record}, :ok ->
      case Runs.put(folder, record) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, record["run"], reason}}
      end
    end)
  end

  defp write(state, lines) do
    Enum.reduce_while(lines, :ok, fn line, :ok ->
      case state.transport.write(state.child, [line, "\n"]) do
        :ok ->
          {:cont, :ok}

        {:error, reason} ->
          {:problem, issue} =
            problem(:unavailable, "Could not write to the Docket child.",
              operation: :write,
              reason: reason
            )

          notify(state, {:problem, issue})
          {:halt, {:error, issue}}
      end
    end)
  end

  defp problem(code, message, details), do: {:problem, issue(code, message, details)}
  defp issue(code, message, details \\ []), do: Map.new([code: code, message: message] ++ details)

  defp incoming_line?({:overlong, _limit}), do: true
  defp incoming_line?(event), do: is_binary(event)

  defp numbered(state, {:problem, %{code: :invalid} = issue}),
    do: {:problem, Map.put(issue, :line_number, state.line_number)}

  defp numbered(_state, effect), do: effect

  defp notify(state, effect, run \\ nil),
    do: dispatch_effect(state, effect, run || effect_run(effect), false)

  @doc false
  def observe(state, effect, run \\ nil), do: dispatch_effect(state, effect, run, true)

  defp dispatch_effect(%{handler: nil}, _effect, _run, _observation), do: {:ok, nil}

  defp dispatch_effect(%{handler: {handler, argument}} = state, effect, run, observation) do
    cond do
      Code.ensure_loaded?(handler) and function_exported?(handler, :handle, 3) ->
        {:ok, handler.handle(effect, argument, runs(state)[run]["ticket"])}

      observation ->
        {:ok, nil}

      true ->
        {:ok, handler.handle(effect, argument)}
    end
  rescue
    error ->
      Logger.error("Docket effect handler raised #{inspect(error.__struct__)}")
      :error
  end

  defp effect_run({:refusal, _, sent}), do: sent["run"]
  defp effect_run({:problem, issue}), do: issue[:run] || issue[:frame]["run"]
  defp effect_run({_, %{"run" => run}}), do: run
  defp effect_run(_), do: nil

  defp close(%{child: nil}), do: :ok
  defp close(state), do: state.transport.close(state.child)
end
