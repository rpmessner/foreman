defmodule Foreman.Runner.Build do
  @moduledoc false
  use GenServer, restart: :temporary

  alias Foreman.BuildMachine
  alias Foreman.Runner.{Effects, Lines, Records, Watch}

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
    {:ok, %{repo: repo, ticket: ticket, opts: opts, view: nil, record: nil, watch_cursor: nil}}
  end

  @impl true
  def handle_call(
        {:observe, {:ok, %{state: :done, stage: %{"from" => "close-out"}} = record}, true},
        _from,
        %{view: %{state: :closing}} = state
      ) do
    {:reply, :retired, %{state | record: record}}
  end

  def handle_call({:observe, record, _driving?}, _from, state) do
    state = reconcile(state, record)
    event = if match?({:ok, _}, record), do: next_event(state)
    {:reply, event, state}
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

  defp advance(state, event, data) do
    case BuildMachine.step(state.view.state, event, data) do
      {next, effects} when is_atom(next) and is_list(effects) ->
        case execute(state, next, effects) do
          :ok ->
            reason =
              if event == :retired,
                do: state.record.stage["reason"] || "retired",
                else: Atom.to_string(event)

            log_transition(state, event, next, reason)
            {:reply, :ok, put_in(state.view.state, next)}

          {:error, reason} ->
            # An effect may have acted already. Never blindly replay the row.
            {cause, text} = effect_failure(reason)
            Lines.hold(state.opts, state.repo, state.ticket, cause, text)

            {:reply, {:error, reason},
             %{state | view: %{state: :held, cause: cause, error: reason, local: true}}}
        end

      {:error, _} = error ->
        {:reply, error, state}
    end
  end

  defp reconcile(%{view: nil} = state, {:unavailable, reason}),
    do: %{state | view: %{state: :unknown, unavailable: reason}}

  defp reconcile(state, {:unavailable, _reason}), do: state

  defp reconcile(%{view: %{local: true}} = state, _record), do: state

  defp reconcile(state, {:ok, %{docket_hold: %{} = hold} = record}),
    do: record_hold(state, record, hold)

  defp reconcile(state, {:ok, %{hold: %{} = hold} = record}),
    do: record_hold(state, record, hold)

  defp reconcile(state, {:error, reason}) do
    Lines.hold(state.opts, state.repo, state.ticket, "rebuild", message(reason))
    %{state | view: %{state: :held, cause: :rebuild, error: reason, local: true}, record: nil}
  end

  defp reconcile(
         %{record: %{stage: same}, view: %{state: previous}} = state,
         {:ok, %{stage: same} = record}
       )
       when previous not in [:held, :unknown], do: %{state | record: record}

  defp reconcile(state, {:ok, record}) do
    log_observed_stages(state, record)
    %{state | view: %{state: record.state}, record: record}
  end

  defp record_hold(state, record, hold) do
    cause = hold["cause"] || "owner"
    reason = hold["reason"] || "recorded hold"
    view = %{state: :held, cause: cause, error: reason}
    if state.view != view, do: Lines.hold(state.opts, state.repo, state.ticket, cause, reason)
    %{state | view: view, record: record}
  end

  defp next_event(%{record: %{questions: questions}} = state) do
    if Enum.any?(questions, &(&1["status"] in ["open", "needs_evidence"])),
      do: nil,
      else: event_for(state)
  end

  defp next_event(state), do: event_for(state)

  defp event_for(%{view: %{state: :waiting}}), do: :go_ready

  defp event_for(%{view: %{state: state}, record: %{report?: true}})
       when state in [:building, :correcting], do: :reported

  defp event_for(_state), do: nil

  defp execute(state, next, effects) do
    interpreter = Keyword.get(state.opts, :effects, {Effects.Unavailable, nil})

    context = %{
      repo: state.repo,
      ticket: state.ticket,
      from: state.view.state,
      to: next,
      record: state.record
    }

    Enum.reduce_while(effects, :ok, fn effect, :ok ->
      case Effects.run(interpreter, effect, context) do
        {:ok, notices} ->
          Enum.each(notices, fn {:agent, worker, address} ->
            Lines.agent(state.opts, state.repo, state.ticket, worker, address)
          end)

          {:cont, :ok}

        {:error, _} = error ->
          {:halt, error}
      end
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

  defp log_stage(%{view: %{state: previous}} = state, next, reason) do
    from = @stages[previous]
    to = @stages[next]

    if from && to && from != to,
      do: Lines.stage(state.opts, state.repo, state.ticket, from, to, reason)
  end

  defp log_stage(_state, _next, _reason), do: :ok

  defp effect_failure({:result_unknown, reason}) when is_binary(reason),
    do: {"result-unknown", reason}

  defp effect_failure(:timeout), do: {"timeout", "effect timed out"}
  defp effect_failure(reason), do: {"missing-rule", message(reason)}

  defp message(text) when is_binary(text), do: text
  defp message(reason), do: inspect(reason, limit: 8, printable_limit: 140)
end
