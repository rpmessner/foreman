defmodule Foreman.Runner.Build do
  @moduledoc false
  use GenServer, restart: :temporary

  alias Foreman.BuildMachine
  alias Foreman.Runner.{Drive, Effects, Hold, Integration, Lines, Records, Watch}

  @stages %{
    waiting: "start",
    briefing: "prepare",
    launching: "prepare",
    designing: "design",
    design_review: "design",
    design_pick: "design",
    rebriefing: "design",
    relaunching: "design",
    building: "build",
    reviewing: "review",
    correcting: "correct",
    trying: "try-it",
    writing_pr: "publish",
    publishing: "publish",
    awaiting_approve: "merge-approval",
    merging: "integrate",
    closing: "close-out",
    done: "end",
    abandoned: "end"
  }

  def start_link(args), do: GenServer.start_link(__MODULE__, args)

  def observe(pid, record, driving?),
    do: GenServer.call(pid, {:observe, record, driving?}, :infinity)

  def watch(pid, mode, initial?, docket_ticket),
    do: GenServer.call(pid, {:watch, mode, initial?, docket_ticket}, :infinity)

  def observe_end(pid), do: GenServer.call(pid, :observe_end, :infinity)
  def step(pid, event, data), do: GenServer.call(pid, {:step, event, data}, :infinity)
  def snapshot(pid), do: GenServer.call(pid, :snapshot, :infinity)

  @impl true
  def init({repo, ticket, opts}) do
    {:ok,
     %{
       repo: repo,
       ticket: ticket,
       opts: opts,
       view: nil,
       record: nil,
       watch_cursor: nil,
       deferred_instructions: MapSet.new(),
       recovery_notice: nil,
       pending: %{}
     }}
  end

  @impl true
  def handle_call(
        {:observe, {:ok, %{state: :done, stage: %{"from" => "close-out"}} = record}, true},
        _from,
        %{view: %{state: :closing}} = state
      ) do
    state = %{state | record: record}
    event = if record.follow_up_pending?, do: next_event(state), else: :retired
    {:reply, event, state}
  end

  def handle_call({:observe, record, driving?}, _from, state) do
    state = reconcile(state, record)

    state =
      if driving? and state.view.state != :held and
           match?({:ok, %{follow_up_pending?: true}}, record),
         do: %{state | view: %{state: :closing}},
         else: state

    if driving? and match?({:ok, _}, record) do
      {event, state} = next_observation(note_deferred_instructions(state))
      {:reply, event, state}
    else
      {:reply, nil, state}
    end
  end

  def handle_call({:watch, mode, initial?, docket_ticket}, _from, state) do
    cursor =
      Watch.observe(
        state.opts,
        state.repo,
        state.ticket,
        {mode, initial?, state.watch_cursor},
        docket_ticket
      )

    {:reply, :ok, %{state | watch_cursor: cursor}}
  end

  def handle_call(:observe_end, _from, state) do
    log_stage(state, :done, state.record.stage["reason"] || "records")
    {:reply, :ok, put_in(state.view.state, :done)}
  end

  def handle_call({:step, event, data}, _from, state) do
    if Records.current?(state.repo, state.ticket, state.record) do
      advance(state, event, data)
    else
      {:reply, {:error, :records_changed}, state}
    end
  end

  def handle_call(:snapshot, _from, state), do: {:reply, state.view, state}

  defp advance(%{view: %{state: :held}} = state, event, _data)
       when event not in [
              :recovery_resume,
              :recovery_owner,
              :owner_released,
              :owner_answered,
              :abandoned
            ],
       do: {:reply, {:error, :held}, state}

  defp advance(%{view: %{state: :reviewing}} = state, :retry_review, data) do
    ctx = effect_context(state, :reviewing, data)

    case Drive.retry_review(state.opts, ctx) do
      {:ok, notices} ->
        log_agents(state, notices)
        {:reply, :ok, state}

      {:error, reason} ->
        hold(state, :reviewing, :retry_review, data, reason)
    end
  end

  defp advance(%{view: %{state: :merging}} = state, :probe_regate, data) do
    case Integration.probe_regate(state.opts, effect_context(state, :merging, data)) do
      {:ok, measured} -> advance(state, :merge_failed, measured)
      {:error, reason} -> hold(state, :merging, :probe_regate, data, reason)
    end
  end

  defp advance(state, :agent_failed, %{result: result} = data) do
    case Drive.invalid_result(state.opts, effect_context(state, :held, data), result) do
      :ok -> advance(state, :agent_failed, Map.delete(data, :result))
      {:error, reason} -> hold(state, :held, :agent_failed, data, reason)
    end
  end

  defp advance(state, :retired, %{follow_up: _} = data) do
    case Drive.complete_follow_up(state.opts, effect_context(state, :done, data)) do
      :ok -> advance(state, :retired, Map.delete(data, :follow_up))
      {:error, reason} -> hold(state, :closing, :retired, data, reason)
    end
  end

  defp advance(%{view: %{state: :held, return_to: return_to}} = state, event, data)
       when event in [:recovery_resume, :owner_released, :owner_answered] do
    if event == :recovery_resume and data[:target] != return_to do
      {:reply, {:error, :wrong_return_to}, state}
    else
      transition(state, event, Map.put(data, :return_to, return_to))
    end
  end

  defp advance(state, event, data), do: transition(state, event, data)

  defp transition(state, event, data) do
    case BuildMachine.step(state.view.state, event, data) do
      {:held, [{:log_hold, _} | _]} when state.view.state == :held ->
        {:reply, {:error, :held}, state}

      {:held, [{:log_hold, _} | _] = effects} ->
        enter_hold(state, state.view.state, event, data, effects, nil)

      {:held, []} when event == :owner_hold ->
        ctx = effect_context(state, :held, Map.put(data, :return_to, state.view.state))

        case Hold.owner(state.opts, ctx) do
          {:ok, []} ->
            Lines.hold(state.opts, state.repo, state.ticket, "owner", data.reason)
            view = %{state: :held, cause: "owner", return_to: state.view.state}
            {:reply, :ok, %{state | view: view, pending: %{}}}

          {:error, reason} ->
            held(state, "owner", data.reason, reason)
        end

      {next, effects} when is_atom(next) and is_list(effects) ->
        case execute(state, next, effects, data) do
          {:ok, pending} ->
            reason =
              if event == :retired,
                do: state.record.stage["reason"] || "retired",
                else: Atom.to_string(event)

            log_transition(state, event, next, reason)
            {:reply, :ok, %{state | view: %{state: next}, pending: pending}}

          {:error, {:retire_keep_unavailable, _} = reason} when next == :abandoned ->
            log_transition(state, event, next, "owner abandoned; retirement unavailable")

            {:reply, {:error, reason},
             %{state | view: %{state: :abandoned, error: reason}, pending: %{}}}

          {:error, reason} when state.view.state == :held ->
            {:reply, {:error, reason}, state}

          {:error, reason} ->
            # An effect may have acted already. Never blindly replay the row.
            hold(state, next, event, data, reason)
        end

      {:error, _} = error ->
        {:reply, error, state}
    end
  end

  defp hold(state, next, event, _data, reason) do
    {cause, text} = effect_failure(reason)

    interrupted =
      if cause == "result-unknown" and next in [:publishing, :merging],
        do: next,
        else: state.view.state

    fault =
      case cause do
        "result-unknown" -> :result_unknown
        "timeout" -> :timeout
        "agent-failed" -> :agent_failed
        "launch-failed" -> :launch_failed
        "install-failed" -> :install_failed
        "usage-limit" -> :usage_limit
        _ -> :no_row
      end

    case BuildMachine.step(interrupted, fault, %{}) do
      {:held, [{:log_hold, _} | _] = effects} when state.view.state != :held ->
        enter_hold(
          state,
          interrupted,
          fault,
          %{reason: text, fact: "#{fault} (runner effect: #{event})"},
          effects,
          reason
        )

      _ ->
        held(state, cause, text, reason)
    end
  end

  defp enter_hold(state, interrupted, event, data, effects, original_error) do
    cause =
      case event do
        :timeout -> "timeout"
        :result_unknown -> "result-unknown"
        :agent_failed -> "agent-failed"
        :launch_failed -> "launch-failed"
        :install_failed -> "install-failed"
        :usage_limit -> "usage-limit"
        _ -> "missing-rule"
      end

    reason = data[:reason] || "no rule for #{event}"

    data =
      Map.merge(data, %{
        cause: cause,
        return_to: interrupted,
        reason: reason,
        fact: data[:fact] || "#{event} (world)"
      })

    Lines.hold(state.opts, state.repo, state.ticket, cause, reason)

    {error, local?} =
      case execute(state, :held, effects, data) do
        {:ok, _} ->
          {original_error, false}

        {:error, error} ->
          Lines.recovery_notice(state.opts, state.repo, state.ticket, message(error))
          {original_error || error, true}
      end

    view = %{
      state: :held,
      return_to: interrupted,
      cause: cause,
      error: error || reason,
      local: local?
    }

    {:reply, if(error, do: {:error, error}, else: :ok), %{state | view: view, pending: %{}}}
  end

  defp held(state, cause, text, reason) do
    Lines.hold(state.opts, state.repo, state.ticket, cause, text)

    {:reply, {:error, reason},
     %{state | view: %{state: :held, cause: cause, error: reason, local: true}}}
  end

  defp reconcile(%{view: nil} = state, {:unavailable, reason}),
    do: %{state | view: %{state: :unknown, unavailable: reason}}

  defp reconcile(state, {:unavailable, _reason}), do: state

  defp reconcile(state, {:ok, %{hold: %{} = hold} = record}),
    do: record_hold(state, record, hold)

  defp reconcile(%{view: %{local: true}} = state, _record), do: state

  defp reconcile(state, {:error, reason}) do
    Lines.hold(state.opts, state.repo, state.ticket, "rebuild", message(reason))
    %{state | view: %{state: :held, cause: :rebuild, error: reason, local: true}, record: nil}
  end

  defp reconcile(
         %{record: %{stage: same}, view: %{state: previous}} = state,
         {:ok, %{stage: same} = record}
       )
       when previous not in [:held, :unknown], do: %{state | record: record}

  defp reconcile(%{view: %{state: :launching}} = state, {:ok, %{state: :building} = record}),
    do: %{state | record: record}

  defp reconcile(
         %{view: %{state: :publishing}} = state,
         {:ok, %{state: :awaiting_approve} = record}
       ),
       do: %{state | record: record}

  defp reconcile(state, {:ok, record}) do
    log_observed_stages(state, record)
    %{state | view: %{state: record.state}, record: record}
  end

  defp record_hold(state, record, hold) do
    cause = hold["cause"] || "owner"
    reason = hold["reason"] || "recorded hold"
    return_to = Hold.return_to(hold) || record.state
    view = %{state: :held, cause: cause, error: reason, return_to: return_to}

    if not match?(%{state: :held, cause: ^cause}, state.view),
      do: Lines.hold(state.opts, state.repo, state.ticket, cause, reason)

    %{state | view: view, record: record}
  end

  defp next_observation(%{view: %{state: :held, return_to: return_to}} = state) do
    case Hold.observe(state.opts, %{
           ticket: state.ticket,
           repo: state.repo,
           record: state.record,
           return_to: return_to
         }) do
      {:notice, text} ->
        if state.recovery_notice != text,
          do: Lines.recovery_notice(state.opts, state.repo, state.ticket, text)

        {nil, %{state | recovery_notice: text}}

      event ->
        {event, state}
    end
  end

  defp next_observation(%{view: %{state: :held}} = state), do: {nil, state}
  defp next_observation(state), do: {next_event(state), %{state | recovery_notice: nil}}

  defp next_event(%{
         view: %{state: phase},
         record: %{instructions: [%{"kind" => "stop"} = instruction | _]}
       })
       when phase not in [:waiting, :done, :abandoned],
       do:
         {:owner_hold,
          %{instruction: instruction, reason: "Owner stop instruction #{instruction["id"]}"}}

  defp next_event(%{view: %{state: phase}, record: %{docket_hold: %{} = hold}})
       when phase not in [:waiting, :done, :abandoned],
       do: {:owner_hold, %{docket_hold: hold, reason: hold["reason"]}}

  defp next_event(%{
         view: %{state: phase},
         record: %{instructions: [%{"kind" => "ordinary"} = instruction | _]}
       })
       when phase not in [:waiting, :done, :abandoned] do
    reason = "Owner instruction #{instruction["id"]} needs recovery"

    {:no_row,
     %{instruction: instruction, reason: reason, fact: "instruction #{instruction["id"]} (owner)"}}
  end

  defp next_event(%{record: %{questions: questions}} = state) do
    if Enum.any?(questions, &(&1["status"] in ["open", "needs_evidence"])),
      do: nil,
      else: event_for(state)
  end

  defp next_event(state), do: event_for(state)

  defp note_deferred_instructions(
         %{view: %{state: phase}, record: %{instructions: instructions}} = state
       )
       when phase in [:held, :waiting] do
    deferred =
      Enum.reduce(instructions, state.deferred_instructions, fn
        %{"kind" => kind, "id" => id}, seen when kind == "ordinary" or phase == :waiting ->
          unless MapSet.member?(seen, id),
            do: Lines.pending_instruction(state.opts, state.repo, state.ticket, id, phase)

          MapSet.put(seen, id)

        _, seen ->
          seen
      end)

    %{state | deferred_instructions: deferred}
  end

  defp note_deferred_instructions(state), do: state

  defp event_for(%{view: %{state: :waiting}, record: %{instructions: [_ | _]}}), do: nil
  defp event_for(%{view: %{state: :waiting}}), do: :go_ready

  defp event_for(%{view: %{state: state}, record: %{report?: true}})
       when state in [:building, :correcting], do: :reported

  defp event_for(%{view: %{state: from}} = state) do
    if not Keyword.has_key?(state.opts, :effects) do
      Drive.observe(state.opts, %{
        repo: state.repo,
        ticket: state.ticket,
        from: from,
        record: state.record,
        pending: state.pending
      })
    end
  end

  defp event_for(_state), do: nil

  defp execute(state, next, effects, data) do
    interpreter = Keyword.get(state.opts, :effects, {Drive, state.opts})

    context = effect_context(state, next, data)

    Enum.reduce_while(effects, {:ok, %{}}, fn effect, {:ok, pending} ->
      case Effects.run(interpreter, effect, %{context | data: Map.merge(data, pending)}) do
        {:ok, notices} ->
          log_agents(state, notices)
          {:cont, {:ok, pending}}

        {:ok, notices, patch} ->
          log_agents(state, notices)
          {:cont, {:ok, Map.merge(pending, patch)}}

        {:error, _} = error ->
          {:halt, error}
      end
    end)
  end

  defp effect_context(state, next, data) do
    %{
      repo: state.repo,
      ticket: state.ticket,
      from: state.view.state,
      to: next,
      record: state.record,
      data: data
    }
  end

  defp log_agents(state, notices) do
    Enum.each(notices, fn
      {:agent, worker, address} ->
        Lines.agent(state.opts, state.repo, state.ticket, worker, address)

      {:pr, url} ->
        Lines.pr(state.opts, state.repo, state.ticket, url)
    end)
  end

  defp log_observed_stages(%{view: %{state: previous}, record: old} = state, %{stages: stages})
       when is_map(old) do
    prior = Map.get(old, :stages, [])
    {prefix, added} = Enum.split(stages, length(prior))
    previous_stage = @stages[previous]
    recorded_stage = get_in(old, [:stage, "to"]) || "start"

    if prefix == prior do
      added =
        if recorded_stage == previous_stage do
          added
        else
          # The interpreter may have announced a stage before its row was read back.
          added |> Enum.drop_while(&(&1["to"] != previous_stage)) |> Enum.drop(1)
        end

      for entry <- added do
        Lines.stage(
          state.opts,
          state.repo,
          state.ticket,
          entry["from"],
          entry["to"],
          entry["reason"] || "records"
        )
      end
    end
  end

  defp log_observed_stages(_state, _record), do: :ok

  defp log_transition(state, :go_ready, :briefing, reason) do
    Lines.stage(state.opts, state.repo, state.ticket, "start", "select", reason)
    Lines.stage(state.opts, state.repo, state.ticket, "select", "prepare", reason)
  end

  defp log_transition(state, _event, next, reason), do: log_stage(state, next, reason)

  defp log_stage(
         %{view: %{state: :held}, record: %{stage: %{"to" => from}}} = state,
         :abandoned,
         reason
       ),
       do: Lines.stage(state.opts, state.repo, state.ticket, from, "end", reason)

  defp log_stage(%{view: %{state: previous}} = state, next, reason) do
    from = @stages[previous]
    to = @stages[next]

    if from && to && from != to,
      do: Lines.stage(state.opts, state.repo, state.ticket, from, to, reason)
  end

  defp log_stage(_state, _next, _reason), do: :ok

  defp effect_failure({:result_unknown, reason}) when is_binary(reason),
    do: {"result-unknown", reason}

  defp effect_failure({event, text})
       when event in [:agent_failed, :launch_failed, :install_failed, :usage_limit],
       do: {String.replace(Atom.to_string(event), "_", "-"), text}

  defp effect_failure(:timeout), do: {"timeout", "effect timed out"}
  defp effect_failure(reason), do: {"missing-rule", message(reason)}

  defp message(text) when is_binary(text), do: text
  defp message(reason), do: inspect(reason, limit: 8, printable_limit: 140)
end
