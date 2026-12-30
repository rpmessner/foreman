defmodule Foreman.Connect.MergeGate do
  @moduledoc false

  alias Foreman.Connect.{Blueprint, Execution, MergeLife, PullRequest, RecordsGate}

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

  defp send_back(record, factory, gate, text) do
    details = if text, do: " Details: #{JSON.encode!(text)}", else: ""
    message = "The pull request was sent back. No merge was attempted.#{details}"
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
    |> fail("Docket refused the merge request (#{refusal["code"]}).")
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
      {_, [drop_intent: nil]} -> clear(record)
      _ -> record
    end
  end

  def stop(record), do: record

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
        when phase in ~w(verified installing closing) and status in ~w(working waiting stopping) ->
          records = gate["records"]

          (status != "waiting" or (phase == "verified" and records["phase"] == "waiting")) and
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

  defp valid_closeout?("closing", gate) do
    map_size(gate) == 6 and
      case gate["result"] do
        %{"outcome" => "merged", "after_merge" => [command]} -> valid_text?(command)
        %{"outcome" => "merged"} = result -> map_size(result) == 1
        %{"outcome" => "failed", "summary" => reason} -> valid_text?(reason)
        _ -> false
      end
  end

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
