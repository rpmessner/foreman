defmodule Foreman.Connect do
  @moduledoc """
  Pure docket conversation. `step/3` returns `{next, lines, effects}`.

  Before using `next` or sending any returned line, the caller commits the
  `{:persist, record}` effects with `Foreman.Runs.put/2`. If a write fails, keep
  the old state and do not send. Other effects are instructions or diagnostics,
  not operations this module performs. Returned lines do not contain newlines.

  Local data requests carry a frame id unique to this sender across reconnects.
  The caller also assigns distinct ask ids within a run. Use `{:retry, id}` to
  repeat an outstanding frame, not a new local request with the same id.
  """

  alias Foreman.Connect.{Execution, MergeGate, QuietAgent, RecordsGate, RunLife, Wire}
  alias Foreman.Runs

  @doc "Uses one caller-selected default factory and the records read from the run store."
  def new(factory, runs \\ %{}, ended \\ MapSet.new()),
    do: %{factory: factory, runs: runs, ended: ended, schemas: Wire.build(), peer_version: nil}

  @doc """
  Steps an incoming JSON line, `{:overlong, limit}` for a line discarded by the reader,
  `:hello` to begin a connection, `{:retry, id}`, or
  `{:send, :agent | :foreman, frame}` for a local progress, ask or finish.

  Incoming lines can carry `:line_number` in context for refusals without an ID.
  Context may supply `%{decline: %{id: id, outcome: outcome, summary: summary}}`
  for a start that cannot be accepted. A `done` request needs both context
  facts `unmerged_commits?: false` and `open_pull_request?: false`.
  """
  def step(state, event, context \\ %{})

  def step(state, :hello, _context) do
    hello = %{
      "type" => "hello",
      "version" => Wire.version(),
      "runs" => Enum.sort(Map.keys(state.runs))
    }

    emit(%{state | peer_version: nil}, [hello], [])
  end

  def step(state, line, context) when is_binary(line) do
    case Wire.decode(line, state.schemas) do
      {:ok, frame} ->
        receive_frame(state, frame, context)

      {:invalid, reason, id} ->
        invalid_line(
          state,
          context,
          reason,
          id,
          "The docket line is not a valid connection frame.",
          line: line
        )

      {:unsupported_version, version} ->
        emit(state, refusal(version, "unsupported_version", nil, nil), [
          problem_effect(:out_of_date, "Docket sent an unsupported connection version.",
            line: line
          ),
          :close_connection
        ])
    end
  end

  def step(state, {:overlong, limit}, context) do
    invalid_line(state, context, "unparseable", nil, "A Docket line exceeded #{limit} bytes.", [])
  end

  def step(state, {:peer_stopping, run}, _context) do
    case Map.fetch(state.runs, run) do
      {:ok, record} -> stop_record(state, record, %{"run" => run}, [])
      :error -> {state, [], []}
    end
  end

  def step(state, {:retry, id}, _context) do
    case pending(state, id) do
      {_, frame} -> emit(state, [frame], [])
      nil -> {state, [], []}
    end
  end

  def step(state, {:send, origin, frame}, context) when origin in [:foreman, :agent] do
    with {:ok, _line} <- Wire.encode(frame, state.schemas),
         {:ok, event} <- request_event(frame),
         nil <- pending(state, frame["id"]),
         {:ok, record} <- Map.fetch(state.runs, frame["run"]),
         :ok <- authorize(record, origin, frame, context) do
      payload = %{
        frame: frame,
        origin: origin,
        context: context,
        allowed: Execution.allowed(record, state.factory)
      }

      send_event(state, record, event, payload)
    else
      :invalid ->
        problem(state, :invalid, "The requested frame is not valid.", frame: frame)

      :merge_pending ->
        problem(state, :not_allowed, "Foreman is handling this run's finish request.",
          frame: frame
        )

      :pending_notice ->
        problem(state, :unavailable, "Wait for Foreman to deliver your pending notice.",
          frame: frame
        )

      :inactive_terminal ->
        problem(state, :not_allowed, "Only the active worker can act. Wait for the child result.",
          frame: frame
        )

      :error ->
        problem(state, :unknown_run, "Foreman does not hold this run.", frame: frame)

      {_, _} ->
        problem(
          state,
          :invalid,
          "This frame id is already in the outbox. Retry the pending frame instead.",
          frame: frame
        )
    end
  end

  defp authorize(record, origin, frame, context) do
    if record["status"] != "finished" and finish_pending?(record),
      do: :merge_pending,
      else: authorize_worker(record, origin, frame, context)
  end

  @doc false
  def finish_pending?(record), do: Enum.any?(record["outbox"], &(&1["type"] == "finish"))

  defp authorize_worker(%{"execution" => _} = record, :agent, frame, %{
         terminal_workspace: {terminal, _}
       }) do
    active? = Execution.active?(record, terminal)
    quiet_abort? = frame["outcome"] == "stopped" and QuietAgent.can_abort?(record, terminal)

    cond do
      not (active? or quiet_abort?) -> :inactive_terminal
      record["merge"] -> :merge_pending
      Execution.blocking_notice?(record) -> :pending_notice
      true -> :ok
    end
  end

  defp authorize_worker(%{"execution" => _}, :agent, _frame, _context), do: :inactive_terminal
  defp authorize_worker(_record, _origin, _frame, _context), do: :ok

  defp request_event(%{"type" => "progress"}), do: {:ok, :progress}
  defp request_event(%{"type" => "ask"}), do: {:ok, :ask}
  defp request_event(%{"type" => "finish"}), do: {:ok, :finish}
  defp request_event(_frame), do: :invalid

  defp send_event(state, record, event, payload) do
    case transition(record, event, payload) do
      {next, [report_checks: nil]} ->
        send_record(state, record, next, payload.frame)

      {next, [record_stage: nil]} ->
        record = %{agent_progress(record, payload) | "stage" => payload.frame["stage"]}

        record =
          case payload.context do
            %{started_workspace: workspace, offer: offer} ->
              record
              |> Map.delete("launch")
              |> Map.put("claim", payload.frame["id"])
              |> Map.put("workspace", workspace)
              |> Execution.start(
                state.factory,
                offer,
                workspace,
                payload.frame["stage"],
                payload.frame["id"]
              )

            %{started_workspace: workspace} ->
              record
              |> Map.delete("launch")
              |> Map.put("claim", payload.frame["id"])
              |> Map.put("workspace", workspace)

            _ ->
              Execution.enter(record, state.factory, payload.frame["stage"], payload.frame["id"])
          end

        send_record(state, record, next, payload.frame)

      {_, [name_allowed_stages: nil]} ->
        allowed = Enum.reject(payload.allowed, &(&1 == :end))
        names = Enum.map_join(allowed, ", ", &Enum.join(&1, "/"))

        message =
          if names == "", do: "No stage is allowed next.", else: "Allowed next stages: #{names}."

        problem(state, :not_allowed, message, allowed: allowed)

      {next, [open_ask: nil]} ->
        frame = payload.frame
        pin = if frame["kind"] == "merge", do: frame["content"]["commit"]
        ask = %{"kind" => frame["kind"], "commit" => pin}

        ask =
          case {frame["kind"], payload.context} do
            {kind, %{terminal_workspace: {terminal, _}}} when kind in ~w(question pictures) ->
              Map.put(ask, "terminal", terminal)

            {"question", %{quiet_ask: {terminal, _}}} ->
              Map.put(ask, "terminal", terminal)

            _ ->
              ask
          end

        record =
          case payload.context do
            %{merge_target: target} -> MergeGate.asked(record, frame, target)
            %{records_target: target} -> RecordsGate.asked(record, frame, target)
            %{closeout_report?: true} -> MergeGate.report_asked(record, frame["ask"])
            %{quiet_ask: {terminal, attempt}} -> QuietAgent.track(record, terminal, attempt)
            _ -> agent_progress(record, payload)
          end

        ask = if frame["content"]["records"] == true, do: Map.put(ask, "records", true), else: ask
        send_record(state, put_in(record["asks"][frame["ask"]], ask), next, frame)

      {_, [blocked_ask: nil]} ->
        problem(state, :not_allowed, "Only foreman can ask for merge approval.",
          frame: payload.frame
        )

      {_, [return_child: nil]} ->
        save(
          state,
          Execution.retiring(record, payload.frame["id"], payload.frame["summary"]),
          [],
          []
        )

      {_, [blocked_child_exit: nil]} ->
        problem(state, :not_allowed, "This worker has not reached an exit of its child stage.",
          frame: payload.frame
        )

      {next, [record_finish: nil]} ->
        frame = payload.frame

        if closeout_finish?(record, frame) do
          # The finish in the outbox is the intent. Preserve the approval and
          # verified command results until Docket settles that exact ID.
          save(state, %{record | "outbox" => record["outbox"] ++ [frame]}, [frame], [])
        else
          record = finish_record(record, frame)

          record =
            if payload.context[:workspace_ended?], do: clear_terminals(record), else: record

          send_record(state, record, next, frame)
        end

      {_, [foreman_only_finish: nil]} ->
        problem(
          state,
          :not_allowed,
          "An agent can only finish with done, or stop a working run with a reason.",
          frame: payload.frame
        )

      {_, [blocked_merge: nil]} ->
        problem(
          state,
          :not_allowed,
          "Merged requires an approved or already merged answer for that commit.",
          frame: payload.frame
        )

      {_, [blocked_finish: nil]} ->
        message =
          case payload.context do
            %{unmerged_commits?: true} ->
              "You cannot finish while this branch has unmerged commits."

            %{open_pull_request?: true} ->
              "You cannot finish while this branch has an open pull request."

            _ ->
              "Done requires a factory exit, no unmerged commits and no open pull request."
          end

        problem(state, :not_allowed, message, frame: payload.frame)

      {:error, _} ->
        problem(state, :out_of_date, "This event is not available in the run's current state.",
          frame: payload.frame
        )
    end
  end

  defp agent_progress(record, %{origin: :agent, context: %{terminal_workspace: {terminal, _}}}),
    do: QuietAgent.track(record, terminal, nil)

  defp agent_progress(record, _), do: record

  @doc false
  def workspace_recovery(record) do
    case transition(record, :recover_workspace, nil) do
      {_, [{effect, nil}]} -> effect
      _ -> nil
    end
  end

  @doc false
  def clear_terminals(record) do
    record = Map.drop(record, ["launch", "claim", "execution"])

    case record do
      %{"workspace" => _} -> put_in(record["workspace"]["terminals"], [])
      _ -> record
    end
  end

  @doc false
  def claim_refused?(%{"claim" => id, "refusals" => refusals}),
    do: Enum.any?(refusals, &(&1["id"] == id))

  def claim_refused?(_), do: false

  defp transition(record, event, payload) do
    status = Enum.find(RunLife.__fsm__(:states), &(Atom.to_string(&1) == record["status"]))
    RunLife.step(status, {event, payload}, record)
  end

  defp send_record(state, record, next, frame) do
    save(state, enqueue(record, next, frame), [frame], [])
  end

  defp enqueue(record, next, frame) do
    %{record | "status" => Atom.to_string(next), "outbox" => record["outbox"] ++ [frame]}
  end

  defp closeout_finish?(record, frame),
    do:
      frame["type"] == "finish" and
        (frame["outcome"] == "merged" or match?(%{"phase" => "closing"}, record["merge"]))

  defp finish_record(record, frame) do
    record = record |> MergeGate.clear() |> Map.delete("merge_approval")
    %{record | "last_outcome" => Map.take(frame, ~w(type outcome summary commit)), "asks" => %{}}
  end

  defp receive_frame(state, %{"type" => "hello", "version" => version}, _context) do
    frames = state.runs |> Enum.sort() |> Enum.flat_map(fn {_, record} -> record["outbox"] end)
    emit(%{state | peer_version: version}, frames, [])
  end

  defp receive_frame(
         state,
         %{"type" => "start", "id" => id, "run" => run} = offer,
         context
       ) do
    cond do
      handled?(state, id) -> emit(state, [ack(id)], [])
      Map.has_key?(state.runs, run) -> emit(state, [ack(id)], [])
      Runs.filename(run) in state.ended -> emit(state, [ack(id)], [])
      true -> start(state, offer, Map.get(context, :decline))
    end
  end

  defp receive_frame(state, %{"type" => "ack", "id" => id}, _context) do
    acknowledge_outgoing(state, id, [])
  end

  # Older Docket versions emit an uncorrelated denial for legacy slot resumes.
  # The runner no longer acts on slot decisions; keep reporting setup errors.
  defp receive_frame(
         state,
         %{"type" => "refusal", "id" => nil, "code" => "not_allowed"},
         _context
       ),
       do: {state, [], []}

  defp receive_frame(state, %{"type" => "refusal"} = frame, _context) do
    case frame["id"] do
      nil -> {state, [], [{:grant_diagnostic, frame}]}
      id -> refuse_outgoing(state, id, frame)
    end
  end

  defp receive_frame(state, %{"type" => type, "id" => id, "run" => run} = frame, _context)
       when type in ["answer", "stop"] do
    reply = ack(id)

    case Map.fetch(state.runs, run) do
      {:ok, record} ->
        if handled?(state, id) do
          emit(state, [reply], [])
        else
          next = %{record | "handled" => [id | record["handled"]]}
          receive_event(state, next, incoming_event(type), frame, reply)
        end

      :error ->
        emit(state, [reply], [])
    end
  end

  defp incoming_event("answer"), do: :answer
  defp incoming_event("stop"), do: :stop

  defp receive_event(state, record, event, frame, reply) do
    case transition(record, event, %{frame: frame}) do
      {next, [deliver_answer: nil]} ->
        ask_id = frame["ask"]
        {ask, asks} = Map.pop(record["asks"], ask_id)
        outcome = Map.take(frame, ~w(type ask outcome commit text option))
        outbox = Enum.reject(record["outbox"], &match?(%{"type" => "ask", "ask" => ^ask_id}, &1))

        updated = %{
          record
          | "status" => Atom.to_string(next),
            "asks" => asks,
            "outbox" => outbox
        }

        updated =
          cond do
            ask["records"] == true ->
              RecordsGate.answered(updated, frame)

            MergeGate.report_ask?(record, ask_id) ->
              MergeGate.settle_report(updated)

            true ->
              updated
              |> Map.put("last_outcome", outcome)
              |> MergeGate.answered(frame, state.factory)
              |> Execution.answer(ask, frame)
          end

        save(state, updated, [reply], [{:answer, frame}])

      {next, [stop_run: nil]} ->
        save(state, stopped(record, next), [reply], [{:stop, frame}])

      {_, [stale_answer: nil]} ->
        discard(state, record, frame, reply, "The answer does not match an open ask and its pin.")

      {:error, _} ->
        discard(state, record, frame, reply, "The run is not waiting for this event.")
    end
  end

  defp stop_record(state, record, frame, effects) do
    case transition(record, :stop, %{frame: frame}) do
      {next, [stop_run: nil]} ->
        save(state, stopped(record, next), [], [{:stop, frame} | effects])

      {:error, _} ->
        save(state, record, [], effects)
    end
  end

  defp stopped(record, next),
    do:
      record
      |> Map.merge(%{"status" => Atom.to_string(next), "asks" => %{}})
      |> RecordsGate.stop()
      |> MergeGate.stop()

  defp discard(state, record, frame, reply, message) do
    save(state, record, [reply], [problem_effect(:out_of_date, message, frame: frame)])
  end

  defp refuse_outgoing(state, id, frame) do
    case Enum.find_value(state.runs, fn {_, record} ->
           if RecordsGate.waiting?(record, id), do: record
         end) do
      nil ->
        refuse_other(state, id, frame)

      record ->
        save(state, RecordsGate.refused(record, frame), [], [
          {:refusal, frame, %{"run" => record["run"]}}
        ])
    end
  end

  defp refuse_other(state, id, frame) do
    case {frame["code"], pending(state, id)} do
      {"unavailable", {_, sent}} ->
        {state, [], [{:refusal, frame, sent}]}

      {_, {record, sent}} ->
        refusal = %{"code" => frame["code"], "id" => id, "type" => sent["type"]}
        recorded = %{record | "refusals" => [refusal | record["refusals"]]}
        effects = [{:refusal, frame, sent}]

        cond do
          claim_refused?(recorded) ->
            stopped_frame = %{"run" => record["run"], "reason" => frame["message"]}
            stop_record(state, without_pending(recorded, id), stopped_frame, effects)

          closeout_finish?(recorded, sent) ->
            remove_pending(state, MergeGate.finish_refused(recorded, sent, frame), id, effects)

          MergeGate.report_ask?(recorded, id) ->
            recorded = %{recorded | "status" => "working", "asks" => %{}}
            remove_pending(state, MergeGate.settle_report(recorded), id, effects)

          true ->
            remove_pending(state, MergeGate.refused(recorded, frame), id, effects)
        end

      {_, nil} ->
        if recorded_refusal?(state, id) do
          {state, [], []}
        else
          {state, [], [{:refusal, frame, nil}]}
        end
    end
  end

  defp recorded_refusal?(state, id) do
    Enum.any?(state.runs, fn {_, record} -> Enum.any?(record["refusals"], &(&1["id"] == id)) end)
  end

  defp acknowledge_outgoing(state, id, effects) do
    case pending(state, id) do
      {record, sent} ->
        record = if record["claim"] == id, do: Map.delete(record, "claim"), else: record

        record =
          if record["status"] != "finished" and closeout_finish?(record, sent),
            do: record |> finish_record(sent) |> Map.put("status", "finished"),
            else: record

        remove_pending(state, record, id, effects)

      nil ->
        {state, [], effects}
    end
  end

  defp pending(state, id) do
    Enum.find_value(state.runs, fn {_, record} ->
      case Enum.find(record["outbox"], &(&1["id"] == id)) do
        nil -> nil
        sent -> {record, sent}
      end
    end)
  end

  defp remove_pending(state, record, id, effects) do
    save(state, without_pending(record, id), [], effects)
  end

  defp without_pending(record, id),
    do: %{record | "outbox" => Enum.reject(record["outbox"], &(&1["id"] == id))}

  defp start(state, offer, decision) do
    record = %{
      "run" => offer["run"],
      "ticket" => offer["ticket"],
      "stage" => [],
      "status" => "offered",
      "asks" => %{},
      "handled" => [offer["id"]],
      "outbox" => [],
      "last_outcome" => nil,
      "refusals" => []
    }

    with {:ok, decline} <- decline_frame(state, offer["run"], decision) do
      reply = ack(offer["id"])

      case RunLife.step(:unseen, {:start, %{decline: decline}}, record) do
        {:offered, [accept: nil]} ->
          save(state, record, [reply], [{:start, offer}])

        {:finished, [decline: nil]} ->
          record = record |> finish_record(decline) |> enqueue(:finished, decline)
          save(state, record, [reply, decline], [])
      end
    else
      :invalid ->
        problem(state, :invalid, "A declined offer needs a stopped or failed finish.",
          decision: decision
        )
    end
  end

  defp decline_frame(_state, _run, nil), do: {:ok, nil}

  defp decline_frame(state, run, %{id: id, outcome: outcome, summary: summary})
       when outcome in ~w(stopped failed) do
    frame = %{
      "type" => "finish",
      "id" => id,
      "run" => run,
      "outcome" => outcome,
      "summary" => summary,
      "commit" => nil
    }

    case Wire.encode(frame, state.schemas) do
      {:ok, _} -> {:ok, frame}
      :invalid -> :invalid
    end
  end

  defp decline_frame(_state, _run, _decision), do: :invalid

  defp handled?(state, id), do: Enum.any?(state.runs, fn {_, run} -> id in run["handled"] end)

  defp ack(id), do: %{"type" => "ack", "id" => id}

  defp save(state, record, frames, effects) do
    next = put_in(state.runs[record["run"]], record)
    emit(next, frames, [{:persist, record} | effects])
  end

  defp emit(state, frames, effects) do
    lines =
      Enum.map(frames, fn frame ->
        {:ok, line} = Wire.encode(frame, state.schemas)
        line
      end)

    {state, lines, effects}
  end

  defp invalid_line(state, context, reason, id, message, details) do
    line = if is_nil(id), do: Map.get(context, :line_number)
    frames = if id || line, do: refusal(state.peer_version, reason, id, line), else: []
    emit(state, frames, [problem_effect(:invalid, message, details)])
  end

  defp refusal(version, reason, id, line) when is_integer(version) and version >= 2,
    do: [%{"type" => "refusal", "id" => id, "line" => line, "reason" => reason}]

  defp refusal(_version, _reason, _id, _line), do: []

  defp problem(state, code, message, details) do
    {state, [], [problem_effect(code, message, details)]}
  end

  defp problem_effect(code, message, details),
    do: {:problem, Map.new([code: code, message: message] ++ details)}
end
