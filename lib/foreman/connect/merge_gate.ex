defmodule Foreman.Connect.MergeGate do
  @moduledoc false

  @max_corrections 2

  alias Foreman.Connect.{
    Blueprint,
    Execution,
    MergeLife,
    MissingCommands,
    PullRequest,
    RecordsGate,
    Runner
  }

  def begin(record, factory, terminal, id, summary, checks) do
    cond do
      is_nil(record["execution"]) or Execution.child?(record) or
          not Execution.active?(record, terminal) ->
        {:error, "Only the active root worker can finish the run."}

      record["merge"] || record["status"] != "working" || Execution.blocking_notice?(record) ->
        {:error, "Wait for Foreman to finish the pending step or deliver its notice."}

      :end not in Execution.allowed(record, factory) ->
        {:error, "Done requires a factory exit."}

      not valid_checks?(checks) ->
        {:error, "Name each check as one nonempty, single-line shell command."}

      true ->
        gate = %{"phase" => "discovering", "id" => id, "summary" => summary}
        gate = if checks == [], do: gate, else: Map.put(gate, "checks", checks)
        {:ok, Map.put(record, "merge", gate)}
    end
  end

  def effect(%{"merge" => gate}) do
    case step(gate, :reconcile) do
      {_, [{effect, nil}]} -> effect
      _ -> nil
    end
  end

  def effect(_), do: nil

  def asked(record, frame, target) do
    record
    |> move(:ask)
    |> put_in(["merge", "target"], target)
    |> put_in(["merge", "ask"], frame["ask"])
  end

  def answered(%{"merge" => %{"ask" => ask} = gate} = record, %{"ask" => ask} = frame, factory) do
    case step(gate, {:answer, frame}) do
      {phase, []} ->
        record
        |> remember_approval()
        |> put_in(["merge", "phase"], to_string(phase))

      {_, [return_to_build: nil]} ->
        send_back(record, factory, gate, frame["text"])
    end
  end

  def answered(record, _frame, _factory), do: record

  def conflict(%{"merge" => gate} = record, factory, reason) do
    case step(gate, :conflict) do
      {_, [return_to_build: nil]} ->
        reason = String.replace(reason, ~r/[[:cntrl:]]+/, " ")

        return_to_build(
          record,
          factory,
          gate,
          "GitHub could not merge this pull request. #{reason}"
        )

      {:error, _} ->
        record
    end
  end

  defp send_back(record, factory, gate, text) do
    details = if text, do: " Details: #{JSON.encode!(text)}", else: ""

    return_to_build(
      record,
      factory,
      gate,
      "The pull request was sent back. No merge was attempted.#{details}"
    )
  end

  defp return_to_build(record, factory, gate, message) do
    notice_id = "merge/#{gate["ask"]}"

    record =
      record
      |> clear()
      |> Map.delete("merge_approval")
      |> put_in(["execution", "sent_back_head"], gate["target"]["commit"])

    case Blueprint.retry_stage(factory, record["stage"]) do
      nil ->
        Execution.notice(
          record,
          notice_id,
          Execution.top(record)["terminal"],
          "#{message} The blueprint does not name a single retry stage. " <>
            "Choose the route back to build, or stop with a reason."
        )

      stage ->
        message = "#{message} Returned to #{Enum.join(stage, "/")}."
        Execution.reenter(record, factory, stage, notice_id, message)
    end
  end

  def refused(
        %{"merge" => %{"phase" => "waiting", "ask" => id}} = record,
        %{"id" => id} = refusal
      ) do
    record
    |> Map.put("status", "working")
    |> Map.put("asks", %{})
    |> fail(
      "Docket refused the merge request (#{refusal["code"]}). #{refusal["message"]} " <>
        "If you ask the owner, quote Docket's message."
    )
  end

  def refused(record, _refusal), do: record

  def dispatch(%{"status" => "working", "merge" => %{"phase" => "checking"}} = record) do
    if approved?(record), do: {:ok, move(record, :dispatch)}, else: {:error, :not_approved}
  end

  def dispatch(_record), do: {:error, :not_approved}

  defp approved?(%{"merge" => %{"ask" => ask, "target" => %{"commit" => pin}}} = record),
    do:
      match?(
        %{"type" => "answer", "outcome" => "approved", "ask" => ^ask, "commit" => ^pin},
        record["last_outcome"]
      )

  def stop(%{"merge" => gate} = record) do
    case step(gate, {:stop, record["last_outcome"]}) do
      {_, [drop_intent: nil]} ->
        clear(record)

      {phase, [cancel_report: nil]} ->
        id = gate["report_ask"]

        record
        |> update_in(["outbox"], &Enum.reject(&1, fn frame -> frame["id"] == id end))
        |> put_in(["merge", "phase"], to_string(phase))
        |> update_in(["merge"], &Map.delete(&1, "report_ask"))

      _ ->
        record
    end
  end

  def stop(record), do: record

  def finish_refused(%{"merge" => %{"phase" => "closing"}} = record, sent, refusal) do
    case {sent["outcome"], MissingCommands.read(refusal)} do
      {"merged", {:ok, commands}} ->
        correct(record, commands, refusal["message"])

      _ ->
        move(record, :block_finish)
    end
  end

  def finish_refused(record, _sent, _refusal), do: record

  defp correct(record, commands, message) do
    correction = Map.put(record["merge"]["correction"] || %{}, "refusal_message", message)
    record = put_in(record, ["merge", "correction"], correction)
    seen = correction["seen"] || []
    rounds = correction["rounds"] || 0
    completed = record["merge"]["result"]["after_merge"] || []
    # Compare as Docket does, but execute and attest to the original bytes.
    known = MapSet.new(seen ++ completed, &String.trim/1)
    commands = Enum.uniq_by(commands, &String.trim/1)
    repeated = Enum.find(commands, &MapSet.member?(known, String.trim(&1)))

    cond do
      repeated ->
        correction_failed(
          record,
          repeated,
          "Docket asked for a step Foreman has already accounted for."
        )

      rounds >= @max_corrections ->
        correction_failed(
          record,
          hd(commands),
          "Docket asked for another step after two corrections."
        )

      true ->
        record
        |> move(:correct)
        |> put_in(["merge", "correction"], %{
          "seen" => seen ++ commands,
          "remaining" => commands,
          "rounds" => rounds + 1,
          "refusal_message" => message
        })
    end
  end

  def correction_command(record), do: List.first(record["merge"]["correction"]["remaining"])

  def run_correction(record), do: move(record, :run_command)

  def correction_passed(record, command) do
    record
    |> move(:command_passed)
    |> update_in(["merge", "correction", "remaining"], &tl/1)
    |> update_in(["merge", "result", "after_merge"], &((&1 || []) ++ [command]))
  end

  def correction_failed(record, command, details, output \\ "") do
    reason =
      "#{record["ticket"]} merged, but this step did not finish: #{inspect(command, limit: :infinity, printable_limit: :infinity)}. " <>
        "#{details} Foreman will not try it again by itself."

    reason =
      case record["merge"]["correction"]["refusal_message"] do
        nil -> reason
        message -> "Docket refused the finish:\n#{message}\n\n#{reason}"
      end

    tail = Runner.output_tail(output)
    reason = if tail == "", do: reason, else: "#{reason}\n\nEnd of output:\n#{tail}"

    record
    |> move(:report_failure)
    |> update_in(["merge"], fn gate ->
      gate
      |> Map.delete("correction")
      |> Map.put("result", %{"outcome" => "failed", "summary" => reason})
    end)
  end

  def report_asked(record, id),
    do: record |> move(:ask_owner) |> put_in(["merge", "report_ask"], id)

  def report_ask?(%{"merge" => %{"phase" => "report_waiting", "report_ask" => id}}, id), do: true
  def report_ask?(_record, _id), do: false

  def settle_report(record),
    do: record |> move(:report_settled) |> update_in(["merge"], &Map.delete(&1, "report_ask"))

  def clear(record), do: record |> drop_ask_frame() |> Map.delete("merge")

  def approval_target(record), do: record["merge_approval"]["target"]

  def valid_approval?(%{"target" => target, "answer" => answer} = approval) do
    map_size(approval) == 2 and PullRequest.valid_target?(target) and
      covers?(answer, target["commit"])
  end

  def valid_approval?(_), do: false

  def verified(record, pin, oid) do
    record
    |> move(:verified)
    |> update_in(["merge"], fn gate ->
      gate |> Map.take(~w(phase id summary)) |> Map.merge(%{"pin" => pin, "merge_commit" => oid})
    end)
  end

  def installing(record, command),
    do: record |> move(:install) |> put_in(["merge", "install"], command)

  def close(record, result) do
    record
    |> move(:close)
    |> update_in(["merge"], &(&1 |> Map.delete("install") |> Map.put("result", result)))
  end

  def approved_finish?(record, pin),
    do: covers?(record["last_outcome"], pin) or covers?(record["merge_approval"]["answer"], pin)

  defp covers?(%{"type" => "answer", "outcome" => outcome, "commit" => pin, "ask" => ask}, pin)
       when is_binary(pin) and outcome in ~w(approved merged), do: valid_text?(ask)

  defp covers?(_answer, _pin), do: false

  defp remember_approval(%{"merge" => %{"target" => target, "ask" => ask}} = record) do
    answer = Map.take(record["last_outcome"] || %{}, ~w(type ask outcome commit))

    if match?(%{"ask" => ^ask}, answer) and covers?(answer, target["commit"]) do
      Map.put(record, "merge_approval", %{"target" => target, "answer" => answer})
    else
      record
    end
  end

  defp remember_approval(record), do: record

  def fail(record, message) do
    {gate, record} = record |> remember_approval() |> Map.pop("merge")
    message = String.replace(message, ~r/[[:cntrl:]]+/, " ")

    Execution.notice(
      record,
      "merge/#{gate["id"]}",
      Execution.top(record)["terminal"],
      "#{message} Return to build or retry from the merge stage when ready."
    )
  end

  def valid?(%{"execution" => %{"stack" => [_]}, "status" => status, "merge" => gate} = record) do
    valid_text?(gate["id"]) and valid_text?(gate["summary"]) and
      valid_checks?(Map.get(gate, "checks", [])) and
      case {gate["phase"], status} do
        {"discovering", "working"} ->
          map_size(Map.delete(gate, "checks")) == 3

        {"waiting", "waiting"} ->
          valid_pin?(gate) and
            record["asks"][gate["ask"]] ==
              %{"kind" => "merge", "commit" => gate["target"]["commit"]}

        {"checking", status} when status in ~w(working stopping) ->
          valid_pin?(gate) and record["last_outcome"]["ask"] == gate["ask"] and
            (status == "working" or record["last_outcome"]["outcome"] == "merged")

        {"dispatched", status} when status in ~w(working stopping) ->
          valid_pin?(gate) and approved?(record)

        {phase, status}
        when phase in ~w(verified installing closing correcting running_correction reporting report_waiting blocked) and
               status in ~w(working waiting stopping) ->
          records = gate["records"]

          (status != "waiting" or phase == "report_waiting" or
             (phase == "verified" and records["phase"] == "waiting")) and
            (phase != "report_waiting" or
               (status == "waiting" and
                  record["asks"][gate["report_ask"]] ==
                    %{"kind" => "question", "commit" => nil})) and
            (phase == "verified" or is_nil(records) or records["phase"] == "complete") and
            RecordsGate.valid?(records, record) and PullRequest.valid_oid?(gate["pin"]) and
            PullRequest.valid_oid?(gate["merge_commit"]) and approved_finish?(record, gate["pin"]) and
            valid_closeout?(phase, Map.delete(gate, "records"))

        _ ->
          false
      end
  end

  def valid?(_), do: false

  defp valid_closeout?("verified", gate), do: map_size(gate) == 5

  defp valid_closeout?("installing", gate),
    do: map_size(gate) == 6 and valid_text?(gate["install"])

  defp valid_closeout?(phase, gate) when phase in ~w(reporting report_waiting) do
    match?(%{"outcome" => "failed"}, gate["result"]) and valid_result?(gate["result"]) and
      if phase == "report_waiting",
        do: map_size(gate) == 7 and valid_text?(gate["report_ask"]),
        else: map_size(gate) == 6
  end

  defp valid_closeout?(phase, gate)
       when phase in ~w(closing blocked correcting running_correction) do
    correction = gate["correction"]

    map_size(Map.delete(gate, "correction")) == 6 and valid_result?(gate["result"]) and
      case {phase, correction} do
        {phase, nil} when phase in ~w(closing blocked) ->
          not Map.has_key?(gate, "correction")

        {phase, %{"seen" => seen, "remaining" => remaining, "rounds" => rounds} = correction} ->
          Map.keys(correction) -- ~w(seen remaining rounds refusal_message) == [] and
            (not Map.has_key?(correction, "refusal_message") or
               valid_text?(correction["refusal_message"])) and
            rounds in 1..@max_corrections and
            gate["result"]["outcome"] == "merged" and
            valid_commands?(seen) and seen != [] and valid_commands?(remaining) and
            Enum.all?(
              remaining,
              &(&1 in seen and &1 not in (gate["result"]["after_merge"] || []))
            ) and
            (phase != "running_correction" or remaining != []) and
            (phase not in ~w(closing blocked) or remaining == [])

        _ ->
          false
      end
  end

  defp valid_result?(%{"outcome" => "merged", "after_merge" => commands} = result),
    do: map_size(result) == 2 and valid_commands?(commands)

  defp valid_result?(%{"outcome" => "merged"} = result), do: map_size(result) == 1

  defp valid_result?(%{"outcome" => "failed", "summary" => reason} = result),
    do: map_size(result) == 2 and valid_text?(reason)

  defp valid_result?(_), do: false

  defp valid_commands?(commands),
    do:
      is_list(commands) and Enum.all?(commands, &valid_text?/1) and
        Enum.uniq(commands) == commands

  defp valid_pin?(gate),
    do:
      map_size(Map.delete(gate, "checks")) == 5 and valid_text?(gate["ask"]) and
        PullRequest.valid_target?(gate["target"])

  defp valid_checks?(checks) do
    is_list(checks) and
      Enum.all?(checks, fn check ->
        valid_text?(check) and String.trim(check) != "" and
          not Regex.match?(~r/[\x00-\x1f\x7f]/, check)
      end)
  end

  defp valid_text?(term), do: is_binary(term) and term != "" and String.valid?(term)

  defp drop_ask_frame(%{"merge" => %{"ask" => id}} = record),
    do: update_in(record["outbox"], &Enum.reject(&1, fn frame -> frame["id"] == id end))

  defp drop_ask_frame(record), do: record

  defp move(record, event) do
    {phase, []} = step(record["merge"], event)
    put_in(record["merge"]["phase"], to_string(phase))
  end

  defp step(%{"phase" => phase}, event) do
    state = Enum.find(MergeLife.__fsm__(:states), &(to_string(&1) == phase))
    MergeLife.step(state, event, nil)
  end
end
