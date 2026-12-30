defmodule Foreman.Connect.RecordsGate do
  @moduledoc false
  alias Foreman.Connect.{PullRequest, RecordsLife}

  @answer_timeout 60_000

  def begin(record) do
    token = Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)
    put_in(record, ["merge", "records"], %{"phase" => "snapshot", "token" => token})
  end

  def effect(record) do
    case gate(record) && step(gate(record), :reconcile) do
      {_, [{effect, nil}]} -> effect
      _ -> nil
    end
  end

  def gate(record), do: record["merge"]["records"]

  def snapshot_saved(record, pin, owners),
    do: record |> move(:snapshot_saved) |> put("pin", pin) |> put("owners", owners)

  def asked(record, frame, target) do
    record
    |> move(:asked)
    |> put("target", target)
    |> put("ask", frame["ask"])
    |> put("deadline", System.system_time(:millisecond) + @answer_timeout)
  end

  def answered(record, %{"ask" => ask} = frame) do
    case gate(record) do
      %{"phase" => "waiting", "ask" => ^ask, "pin" => pin} ->
        if frame["outcome"] == "approved" and frame["commit"] == pin do
          move(record, :approved)
        else
          details = if frame["text"] in [nil, ""], do: "", else: " #{frame["text"]}"
          clean(record, "Docket answered #{frame["outcome"]}.#{details}")
        end

      _ ->
        record
    end
  end

  def refused(record, %{"id" => id} = frame) do
    if waiting?(record, id),
      do: clean(record, "Docket refused the records request (#{frame["code"]})."),
      else: record
  end

  def waiting?(record, id), do: match?(%{"phase" => "waiting", "ask" => ^id}, gate(record))

  def expired(record, id) do
    if waiting?(record, id) and gate(record)["deadline"] <= System.system_time(:millisecond),
      do: clean(record, "Docket did not answer the records request in time."),
      else: record
  end

  def stop(record) do
    case gate(record) do
      %{"phase" => phase} when phase in ~w(snapshot publishing waiting approved) ->
        clean(record, "Run stopped before the records merge was dispatched.")

      _ ->
        record
    end
  end

  def dispatch(record), do: move(record, :dispatch)
  def verified(record, oid), do: record |> move(:verified) |> put("merged", oid)

  def clean(record, reason \\ nil) do
    ask = gate(record)["ask"]

    record =
      if waiting?(record, ask) do
        record
        |> update_in(["asks"], &Map.delete(&1, ask))
        |> update_in(["outbox"], &Enum.reject(&1, fn frame -> frame["id"] == ask end))
        |> then(fn record ->
          if record["status"] == "waiting", do: Map.put(record, "status", "working"), else: record
        end)
      else
        record
      end

    record |> move(:clean) |> put("reason", reason)
  end

  def synced(record, result) do
    case result do
      {:ok, oid} -> record |> clean() |> put("advanced", oid)
      {:error, reason} -> clean(record, reason)
    end
  end

  def complete(record) do
    record
    |> move(:complete)
    |> update_in(["merge", "records"], &Map.take(&1, ~w(phase advanced)))
  end

  def valid?(nil, _record), do: true

  def valid?(%{"phase" => "complete"} = gate, _record),
    do: optional_oid?(gate["advanced"]) and Map.keys(gate) -- ~w(phase advanced) == []

  def valid?(%{"phase" => phase, "token" => token} = gate, record) do
    is_binary(token) and Regex.match?(~r/\A[0-9a-f]{32}\z/, token) and
      optional_oid?(gate["pin"]) and optional_oid?(gate["merged"]) and
      optional_oid?(gate["advanced"]) and (is_nil(gate["reason"]) or text?(gate["reason"])) and
      valid_owners?(gate["owners"]) and
      (is_nil(gate["target"]) or pinned?(gate)) and
      case phase do
        "snapshot" ->
          map_size(gate) == 2 and record["status"] == "working"

        "publishing" ->
          PullRequest.valid_oid?(gate["pin"]) and record["status"] == "working"

        "waiting" ->
          pinned?(gate) and text?(gate["ask"]) and is_integer(gate["deadline"]) and
            record["status"] == "waiting" and
            record["asks"][gate["ask"]] == %{
              "kind" => "merge",
              "commit" => gate["pin"],
              "records" => true
            }

        phase when phase in ~w(approved dispatched syncing cleaning) ->
          record["status"] in ~w(working stopping) and
            (phase == "cleaning" or pinned?(gate)) and
            (phase != "syncing" or PullRequest.valid_oid?(gate["merged"]))

        _ ->
          false
      end
  end

  def valid?(_, _), do: false

  defp pinned?(gate),
    do: PullRequest.valid_target?(gate["target"]) and gate["pin"] == gate["target"]["commit"]

  defp valid_owners?(nil), do: true
  defp valid_owners?(owners), do: is_list(owners) and Enum.all?(owners, &text?/1)

  defp optional_oid?(nil), do: true
  defp optional_oid?(oid), do: PullRequest.valid_oid?(oid)
  defp text?(value), do: is_binary(value) and String.valid?(value)

  defp put(record, key, value), do: put_in(record, ["merge", "records", key], value)

  defp move(record, event) do
    {phase, []} = step(gate(record), event)
    put(record, "phase", to_string(phase))
  end

  defp step(%{"phase" => phase}, event) do
    state = Enum.find(RecordsLife.__fsm__(:states), &(to_string(&1) == phase))
    RecordsLife.step(state, event, nil)
  end
end
