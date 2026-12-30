defmodule Foreman.Agent.Commands do
  @moduledoc false
  alias Foreman.Connect.Session

  def run(session, terminal, ["ask-lead", question], _facts)
      when is_binary(question) and question != "" do
    id = Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
    Session.lead_message(session, terminal, {:ask_lead, id, question})
  end

  def run(session, terminal, ["answer-child", id, answer], _facts)
      when is_binary(id) and id != "" and is_binary(answer) and answer != "",
      do: Session.lead_message(session, terminal, {:answer_child, id, answer})

  def run(session, terminal, action, facts) do
    with {:ok, %{"run" => run, "workspace" => workspace} = identity} <-
           Session.run_for_terminal(session, terminal) do
      context = %{terminal_workspace: {terminal, workspace}}

      case action do
        ["done", summary | checks] when is_binary(summary) and summary != "" ->
          cond do
            identity["runner_root"] ->
              Session.root_done(session, terminal, summary, checks)

            checks != [] ->
              {:error, "Only the lead worker can name merge checks."}

            identity["child"] ->
              submit(session, finish_frame(run, summary), context, "Child result recorded.")

            true ->
              finish(session, run, summary, context, facts, workspace)
          end

        _ ->
          perform(session, run, action, context)
      end
    else
      {:error, %{message: sentence}} -> {:error, sentence}
    end
  end

  defp perform(session, run, ["stage", path], context) when is_binary(path) do
    parts = String.split(path, "/")
    frame = %{"type" => "progress", "run" => run, "stage" => parts, "note" => ""}

    case Session.request(session, {:send, :agent, frame}, Map.put(context, :stage_command?, true)) do
      {:ok, _, :starting_child} ->
        {:ok,
         "Stage #{path} set. Do not edit the worktree until Foreman returns the child's result."}

      {:ok, _} ->
        {:ok, "Stage #{path} set."}

      {:error, %{allowed: []}} ->
        {:error, "No stage is allowed next."}

      {:error, %{allowed: allowed}} ->
        names = Enum.map_join(allowed, ", ", &Enum.join(&1, "/"))
        {:error, "Stage #{path} is not allowed next. You can enter these stages next: #{names}."}

      {:error, %{message: sentence}} ->
        {:error, sentence}
    end
  end

  defp perform(session, run, ["ask", kind, content], context)
       when kind in ["question", "pictures"] and is_map(content) do
    frame = %{
      "type" => "ask",
      "run" => run,
      "kind" => kind,
      "ask" => Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false),
      "content" => content
    }

    sentence =
      case kind do
        "question" -> "You will be told when your question is answered."
        "pictures" -> "You will be told when your pictures are reviewed."
      end

    submit(session, frame, context, sentence)
  end

  defp perform(session, run, ["abort", reason], context) when is_binary(reason) do
    frame = %{"type" => "finish", "run" => run, "outcome" => "stopped", "summary" => reason}
    submit(session, frame, context, "Run stopped.")
  end

  defp perform(_session, _run, _action, _context),
    do: {:error, "Use stage, ask, ask-lead, answer-child, done or abort."}

  defp finish(session, run, summary, context, facts, workspace) do
    case facts.check(workspace) do
      {:ok, result} ->
        submit(session, finish_frame(run, summary), Map.merge(result, context), "Run finished.")

      {:error, :git} ->
        {:error, "Foreman could not check the run's branch for unmerged commits."}

      {:error, :github} ->
        {:error, "Foreman could not check GitHub for an open pull request."}
    end
  end

  defp finish_frame(run, summary),
    do: %{"type" => "finish", "run" => run, "outcome" => "done", "summary" => summary}

  defp submit(session, frame, context, success) do
    case Session.request(session, {:send, :agent, frame}, context) do
      {:ok, _} -> {:ok, success}
      {:error, %{message: sentence}} -> {:error, sentence}
    end
  end
end
