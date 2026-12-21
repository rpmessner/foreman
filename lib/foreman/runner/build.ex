defmodule Foreman.Runner.Build do
  @moduledoc false
  use GenServer, restart: :temporary

  alias Foreman.BuildMachine
  alias Foreman.Runner.{Drive, Effects, Integration, Lines, Question, Records, Watch}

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

  def observe(pid, record, driving?, question \\ nil),
    do: GenServer.call(pid, {:observe, record, driving?, question}, :infinity)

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
       pending: %{}
     }}
  end

  @impl true
  def handle_call(
        {:observe, {:ok, %{state: :done, stage: %{"from" => "close-out"}} = record}, true, nil},
        _from,
        %{view: %{state: :closing}} = state
      ) do
    state = %{state | record: record}
    event = if record.follow_up_pending?, do: next_event(state), else: :retired
    {:reply, event, state}
  end

  def handle_call({:observe, record, driving?, question}, _from, state) do
    state = reconcile(state, record)

    state =
      if driving? and match?({:ok, %{follow_up_pending?: true}}, record),
        do: %{state | view: %{state: :closing}},
        else: state

    event = observed_event(state, record, driving?, question)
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

  defp advance(state, event, data) do
    case BuildMachine.step(state.view.state, event, data) do
      {next, effects} when is_atom(next) and is_list(effects) ->
        case execute(state, next, effects, data) do
          {:ok, pending} ->
            reason =
              if event == :retired,
                do: state.record.stage["reason"] || "retired",
                else: Atom.to_string(event)

            log_transition(state, event, next, reason)

            view =
              if event == :question,
                do: %{state: next, return_to: state.view.state},
                else: %{state: next}

            {:reply, :ok, %{state | view: view, pending: pending}}

          {:error, reason} ->
            # An effect may have acted already. Never blindly replay the row.
            hold(state, next, event, data, reason)
        end

      {:error, _} = error ->
        {:reply, error, state}
    end
  end

  defp hold(state, :held, event, %{reason: text}, reason) do
    cause =
      if event == :no_row,
        do: "missing-rule",
        else: String.replace(Atom.to_string(event), "_", "-")

    held(state, cause, text, reason)
  end

  defp hold(state, _next, _event, _data, reason) do
    {cause, text} = effect_failure(reason)
    held(state, cause, text, reason)
  end

  defp held(state, cause, text, reason) do
    Lines.hold(state.opts, state.repo, state.ticket, cause, text)

    {:reply, {:error, reason},
     %{state | view: %{state: :held, cause: cause, error: reason, local: true}}}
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

  defp reconcile(%{view: %{state: :launching}} = state, {:ok, %{state: next} = record})
       when next in [:building, :designing],
       do: %{state | record: record}

  defp reconcile(%{view: %{state: :relaunching}} = state, {:ok, %{state: :building} = record}),
    do: %{state | record: record}

  defp reconcile(
         %{view: %{state: :publishing}} = state,
         {:ok, %{state: :awaiting_approve} = record}
       ) do
    if state.record.stage["to"] == "build" do
      for %{"from" => "build", "to" => "publish"} = row <-
            Enum.drop(record.stages, length(state.record.stages)) do
        Lines.stage(state.opts, state.repo, state.ticket, "build", "publish", row["reason"])
      end
    end

    %{state | record: record}
  end

  defp reconcile(state, {:ok, record}) do
    log_observed_stages(state, record)
    %{state | view: Map.take(record, [:state, :return_to]), record: record}
  end

  defp record_hold(state, record, hold) do
    cause = hold["cause"] || "owner"
    reason = hold["reason"] || "recorded hold"
    view = %{state: :held, cause: cause, error: reason}
    if state.view != view, do: Lines.hold(state.opts, state.repo, state.ticket, cause, reason)
    %{state | view: view, record: record}
  end

  defp observed_event(state, {:ok, _}, true, nil), do: next_event(state)

  defp observed_event(%{view: %{state: from}} = state, {:ok, record}, true, question)
       when is_binary(question) do
    cond do
      from not in [:designing, :building, :correcting] ->
        {:ignored_question, "build is in #{from}"}

      open_question?(state) ->
        {:ignored_question, "ticket already has an open Docket question"}

      true ->
        case Question.read_text(question, get_in(record, [:fields, "Worktree"]), state.ticket) do
          {:ok, text} -> {:question, %{question: text}}
          {:error, reason} -> {:ignored_question, reason}
        end
    end
  end

  defp observed_event(_state, _record, true, question) when is_binary(question),
    do: {:ignored_question, "build records could not be read"}

  defp observed_event(_state, _record, _driving?, _question), do: nil

  defp next_event(%{view: %{state: :asked}} = state), do: event_for(state)
  defp next_event(state), do: if(not open_question?(state), do: event_for(state))

  defp open_question?(state) do
    Enum.any?(state.record[:questions] || [], &(&1["status"] in ["open", "needs_evidence"]))
  end

  defp event_for(%{view: %{state: :waiting}}), do: :go_ready

  defp event_for(%{view: %{state: :building}, record: %{report?: true}} = state),
    do: Drive.reported(state.opts, state.repo, state.ticket)

  defp event_for(%{view: %{state: :correcting}, record: %{report?: true}}), do: :reported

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

  # The writer starts before the publish gates; dispatch records publish after they pass.
  defp log_transition(%{view: %{state: :building}}, :reported, :writing_pr, _reason), do: :ok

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

  defp effect_failure({event, text})
       when event in [:agent_failed, :launch_failed, :install_failed],
       do: {String.replace(Atom.to_string(event), "_", "-"), text}

  defp effect_failure(:timeout), do: {"timeout", "effect timed out"}
  defp effect_failure(reason), do: {"missing-rule", message(reason)}

  defp message(text) when is_binary(text), do: text
  defp message(reason), do: inspect(reason, limit: 8, printable_limit: 140)
end
