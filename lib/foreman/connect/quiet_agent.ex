defmodule Foreman.Connect.QuietAgent do
  @moduledoc false
  use Foreman.Fsm

  alias Foreman.Connect.Execution

  initial(:listening)
  state(:listening)
  state(:reminded_once)
  state(:reminded_twice)
  state(:escalated)

  event(:quiet)
  effects([:remind, :escalate])

  transition(:quiet, from: :listening, to: :reminded_once, do: [remind: nil])
  transition(:quiet, from: :reminded_once, to: :reminded_twice, do: [remind: nil])
  transition(:quiet, from: :reminded_twice, to: :escalated, do: [escalate: nil])
  ignore(:quiet, from: :escalated)

  @reminder "You finished your turn without handing off this run. Continue the work, or use the appropriate Foreman command from your start prompt: stage, ask, done, ask-lead, answer-child, or abort."

  def candidate(
        %{
          "status" => "working",
          "asks" => asks,
          "execution" => %{"stack" => [%{"state" => "active"} = entry | _]}
        } = record
      )
      when map_size(asks) == 0 and not is_map_key(record, "merge") do
    if is_nil(entry["lead_question"]) and is_nil(Execution.pending_notice(record)) and
         entry["quiet"]["phase"] != "escalated",
       do: entry["terminal"]
  end

  def candidate(_record), do: nil

  def can_abort?(record, terminal) do
    match?(
      [
        %{"state" => "active", "quiet" => %{"phase" => "escalated"}},
        %{"terminal" => ^terminal} | _
      ],
      record["execution"]["stack"]
    )
  end

  def valid_attempt?(nil), do: true

  def valid_attempt?(%{"phase" => phase, "message" => message}),
    do: phase in ~w(reminded_once reminded_twice escalated) and is_binary(message)

  def valid_attempt?(_), do: false

  def action(record) do
    [entry | parents] = record["execution"]["stack"]
    phase = Enum.find(__fsm__(:states), &(to_string(&1) == entry["quiet"]["phase"])) || :listening

    case step(phase, :quiet, nil) do
      {next, [remind: nil]} ->
        {:send, entry["terminal"], @reminder, attempt(next, @reminder)}

      {:escalated, [escalate: nil]} ->
        case parents do
          [parent | _] ->
            path = Enum.join(entry["path"], "/")
            child = entry["terminal"]

            text =
              "Child #{path} (terminal #{child}) stopped responding after 2 reminders. " <>
                "Send it guidance with hc send #{child}, wait, or use abort with a reason."

            {:send, parent["terminal"], text, attempt(:escalated, text)}

          [] ->
            ticket = record["ticket"]

            text =
              "The agent for #{ticket} stopped responding after 2 reminders. The run is waiting. What should the agent do next?"

            content = %{"title" => "Foreman is waiting on #{ticket}", "text" => text}
            {:ask, content, attempt(:escalated, text)}
        end
    end
  end

  def track(%{"execution" => %{"stack" => stack}} = record, terminal, attempt) do
    put_in(
      record["execution"]["stack"],
      Enum.map(stack, fn
        %{"terminal" => ^terminal} = entry when is_nil(attempt) -> Map.delete(entry, "quiet")
        %{"terminal" => ^terminal} = entry -> Map.put(entry, "quiet", attempt)
        entry -> entry
      end)
    )
  end

  def track(record, _terminal, _attempt), do: record

  defp attempt(phase, text), do: %{"phase" => to_string(phase), "message" => text}
end
