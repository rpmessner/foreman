defmodule Foreman.Connect.Execution do
  @moduledoc false

  alias Foreman.Connect.{Blueprint, ChildLife}

  def start(record, factory, offer, workspace, entry, id) do
    [terminal] = workspace["terminals"]

    root = %{
      "path" => [],
      "worker" => Blueprint.root_worker(factory),
      "terminal" => terminal,
      "state" => "active"
    }

    offer = Map.take(offer, ~w(run ticket title body project checkout))

    record
    |> Map.put("execution", %{"offer" => offer, "stack" => [root], "notices" => []})
    |> enter(factory, entry, id)
  end

  def enter(%{"execution" => %{"stack" => [current | rest]}} = record, factory, path, id) do
    %{"worker" => own_worker} = current = Map.delete(current, "returned")

    stack =
      case Blueprint.stage(factory, path) do
        %{"worker" => worker} when worker != own_worker ->
          entry = %{
            "path" => path,
            "worker" => worker,
            "state" => "pending",
            "name" => child_name(record["workspace"]["worktree"], id)
          }

          [entry, current | rest]

        _ ->
          [current | rest]
      end

    put_in(record["execution"]["stack"], stack)
  end

  def enter(record, _factory, _path, _id), do: record

  def reenter(record, factory, path, id, message) do
    record = enter(%{record | "stage" => path}, factory, path, id)

    case top(record) do
      %{"terminal" => terminal} ->
        notice(record, id, terminal, message)

      %{"state" => "pending"} ->
        update_in(record["execution"]["stack"], fn [child | rest] ->
          [Map.put(child, "revision", message) | rest]
        end)
    end
  end

  def allowed(%{"execution" => _} = record, factory) do
    current = top(record)
    returned = current["returned"]

    Blueprint.scoped_next(
      factory,
      current["path"],
      current["worker"],
      returned || record["stage"],
      not is_nil(returned)
    )
  end

  def allowed(record, factory), do: Blueprint.next(factory, record["stage"])

  def active?(%{"execution" => _} = record, terminal) do
    match?(%{"terminal" => ^terminal, "state" => "active"}, top(record))
  end

  def child?(%{"execution" => %{"stack" => [_, _ | _]}}), do: true
  def child?(_), do: false

  def child_terminal?(%{"execution" => %{"stack" => stack}}, terminal) do
    stack |> Enum.drop(-1) |> Enum.any?(&(&1["terminal"] == terminal))
  end

  def child_terminal?(_record, _terminal), do: false

  def top(record), do: List.first(record["execution"]["stack"] || [])

  def child_effect(record) do
    if child?(record) do
      case ChildLife.step(phase(top(record)), :reconcile, nil) do
        {_, [{effect, nil}]} -> effect
        _ -> nil
      end
    end
  end

  def launching(record), do: update_top(record, :launch, & &1)

  def attached(record, terminal) do
    record
    |> update_top(:attached, &(&1 |> Map.delete("revision") |> Map.put("terminal", terminal)))
    |> update_in(["workspace", "terminals"], &(&1 ++ [terminal]))
  end

  def retiring(record, id, summary) do
    child = top(record)

    record
    |> drop_notice("lead-question/#{child["lead_question"]}")
    |> update_in(["execution", "notices"], fn notices ->
      Enum.reject(notices, fn notice ->
        notice["terminal"] == child["terminal"] and
          String.starts_with?(notice["id"], "lead-answer/")
      end)
    end)
    |> update_top(:done, fn scope ->
      scope
      |> Map.delete("lead_question")
      |> Map.put("result", %{"id" => id, "summary" => summary})
    end)
  end

  def returned(record) do
    record = update_top(record, :ended, & &1)
    [child, parent | rest] = record["execution"]["stack"]
    %{"id" => id, "summary" => summary} = child["result"]
    path = Enum.join(child["path"], "/")

    record
    |> put_in(["execution", "stack"], [Map.put(parent, "returned", child["path"]) | rest])
    |> update_in(["workspace", "terminals"], &List.delete(&1, child["terminal"]))
    |> notice(
      "child/#{id}",
      parent["terminal"],
      "Child #{path} finished: #{JSON.encode!(summary)}. You may edit the worktree again."
    )
  end

  def answer(record, %{"terminal" => terminal, "kind" => kind}, frame)
      when kind in ~w(question pictures) do
    details =
      Enum.map_join(["option", "text"], "", fn key ->
        case frame[key] do
          nil -> ""
          value -> "; #{key}: #{JSON.encode!(value)}"
        end
      end)

    message =
      if frame["outcome"] == "unanswered" do
        item = if kind == "question", do: "the question", else: "the picture review"

        "The owner set #{item} aside. Continue with your recommendation, " <>
          "or stop the run with a reason if you cannot continue.#{details}"
      else
        "Owner #{kind} outcome: #{frame["outcome"]}#{details}"
      end

    notice(record, "answer/#{frame["ask"]}", terminal, message)
  end

  def answer(record, _ask, _frame), do: record

  def lead_message(record, terminal, {:ask_lead, id, question}) do
    case record["execution"]["stack"] do
      [%{"terminal" => ^terminal, "state" => "active"} = child, parent | rest] ->
        if child["lead_question"] do
          {:error, "Your lead already has an open question from you."}
        else
          stack = [Map.put(child, "lead_question", id), parent | rest]

          next =
            record
            |> put_in(["execution", "stack"], stack)
            |> notice(
              "lead-question/#{id}",
              parent["terminal"],
              "Question from child #{Enum.join(child["path"], "/")}: #{JSON.encode!(question)}. " <>
                "Use answer-child #{id} '<answer>' with the Foreman command from your start prompt."
            )

          {:ok, next, "Question recorded. You can keep working."}
        end

      _ ->
        {:error, "Only the active child worker can ask its lead."}
    end
  end

  def lead_message(record, terminal, {:answer_child, id, text}) do
    stack = record["execution"]["stack"] || []

    child =
      stack
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.find_value(fn
        [%{"lead_question" => ^id, "state" => "active"} = child, %{"terminal" => ^terminal}] ->
          child

        _ ->
          nil
      end)

    if child do
      stack = Enum.map(stack, &if(&1 == child, do: Map.delete(&1, "lead_question"), else: &1))

      next =
        record
        |> put_in(["execution", "stack"], stack)
        |> drop_notice("lead-question/#{id}")
        |> notice("lead-answer/#{id}", child["terminal"], "Lead answer: #{JSON.encode!(text)}")

      {:ok, next, "Answer recorded."}
    else
      {:error, "There is no open child question with that ID for this terminal."}
    end
  end

  def blocking_notice?(record) do
    Enum.any?(record["execution"]["notices"] || [], fn notice ->
      not String.starts_with?(notice["id"], ["lead-question/", "lead-answer/"]) and
        active?(record, notice["terminal"])
    end)
  end

  def pending_notice(record) do
    Enum.find(record["execution"]["notices"] || [], fn notice ->
      String.starts_with?(notice["id"], "lead-question/") or active?(record, notice["terminal"])
    end)
  end

  def mark_notice(record, id) do
    update_in(record["execution"]["notices"], fn notices ->
      Enum.map(notices, fn n -> if n["id"] == id, do: %{n | "attempted" => true}, else: n end)
    end)
  end

  def drop_notice(record, id),
    do: update_in(record["execution"]["notices"], &Enum.reject(&1, fn n -> n["id"] == id end))

  def notice(%{"execution" => _} = record, id, terminal, message) do
    entry = %{"id" => id, "terminal" => terminal, "message" => message, "attempted" => false}
    update_in(record["execution"]["notices"], &(&1 ++ [entry]))
  end

  def notice(record, _id, _terminal, _message), do: record

  defp update_top(record, event, change) do
    [current | rest] = record["execution"]["stack"]
    {next, []} = ChildLife.step(phase(current), event, nil)

    put_in(record["execution"]["stack"], [%{change.(current) | "state" => to_string(next)} | rest])
  end

  defp child_name(worktree, id) do
    token = :crypto.hash(:sha256, [worktree, <<0>>, id]) |> Base.encode16(case: :lower)
    "fm-child-" <> binary_part(token, 0, 22)
  end

  defp phase(frame), do: String.to_existing_atom(frame["state"])
end
