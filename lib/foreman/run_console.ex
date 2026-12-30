defmodule Foreman.RunConsole do
  @moduledoc false
  @behaviour Foreman.Connect.Handler

  alias Foreman.FactorySpec.Check

  def line(message, ticket \\ nil) do
    {_, time} = :calendar.local_time()
    stamp = time |> Time.from_erl!() |> Time.to_iso8601()
    prefix = if ticket, do: "#{ticket}: ", else: ""
    IO.puts(Check.one_line("#{stamp} #{prefix}#{message}"))
  end

  @impl true
  def handle(:connected, _, _), do: line("Connected to docket.")
  def handle(:disconnected, _, _), do: line("Not connected to docket; trying again.")
  def handle({:start, _}, _, ticket), do: line("Run offered.", ticket)
  def handle({:answer, _}, _, ticket), do: line("Answer received.", ticket)

  def handle({:child_started, terminal}, _, ticket),
    do: line("Agent started in #{terminal}.", ticket)

  def handle({:outgoing, %{"type" => "progress"}, %{"terminals" => [terminal]}, _}, _, ticket),
    do: line("Agent started in #{terminal}.", ticket)

  def handle({:outgoing, %{"type" => "ask", "kind" => "question"}, _, sent}, _, ticket),
    do: line(if(sent, do: "Question sent.", else: "Question queued for docket."), ticket)

  def handle({:outgoing, %{"type" => "ask", "kind" => "pictures"}, _, sent}, _, ticket),
    do: line(if(sent, do: "Pictures sent.", else: "Pictures queued for docket."), ticket)

  def handle(
        {:outgoing, %{"type" => "ask", "kind" => "merge", "content" => content}, _, sent},
        _,
        ticket
      ) do
    kind = if content["records"], do: "Records merge approval", else: "Merge approval"
    action = if sent, do: "#{kind} asked for", else: "#{kind} queued for"
    line("#{action} #{content["pull"]}.", ticket)
  end

  def handle({:outgoing, %{"type" => "finish", "outcome" => "failed"} = frame, _, _}, _, ticket),
    do: line(sentence("Run failed: #{frame["summary"]}"), ticket)

  def handle({:outgoing, %{"type" => "finish", "outcome" => "merged"} = frame, _, _}, _, ticket),
    do: line("Merged #{String.slice(frame["commit"], 0, 7)}.", ticket)

  def handle({:outgoing, %{"type" => "finish", "outcome" => outcome}, _, _}, _, ticket),
    do: line("Run finished (#{outcome}).", ticket)

  def handle({:problem, %{message: message} = problem}, _, ticket) do
    detail = if problem[:reason], do: " #{inspect(problem.reason)}.", else: ""
    line("#{message}#{detail}", ticket)
  end

  def handle({:grant_diagnostic, frame}, _, _),
    do: line(sentence("Docket: #{frame["message"] || frame["code"]}"))

  def handle({:refusal, frame, _}, _, ticket),
    do: line(sentence("Docket refused a message: #{frame["message"] || frame["code"]}"), ticket)

  def handle({:unreadable_run, %{file: file, reason: reason}}, _, _),
    do: line("Could not read saved run #{file}: #{inspect(reason)}.")

  def handle({:workspace_retry, reason}, _, ticket),
    do: line("Could not update the run; trying again: #{reason_text(reason)}", ticket)

  def handle({:agent_lookup_timeout, terminal}, _, ticket),
    do: line("Could not check agent #{terminal}: hc get timed out.", ticket)

  def handle({:merged_workspace, :ok}, _, ticket),
    do: line("Removed the merged worktree and local branch.", ticket)

  def handle({:merged_workspace, {:error, reason}}, _, ticket),
    do: line("Workspace cleanup stopped: #{reason_text(reason)}", ticket)

  def handle({:records_saved, oid}, _, ticket),
    do: line("Saved docket records at #{String.slice(oid, 0, 7)}.", ticket)

  def handle({:records_problem, reason}, _, ticket),
    do: line("Records round: #{reason_text(reason)}", ticket)

  def handle({:merge_problem, reason}, _, ticket),
    do: line("Could not finish the run: #{reason_text(reason)}", ticket)

  def handle(_, _, _), do: :ok

  defp reason_text(%{message: message}), do: sentence(message)
  defp reason_text(reason) when is_binary(reason), do: sentence(reason)
  defp reason_text(reason), do: sentence(inspect(reason))

  defp sentence(text) do
    text = String.trim_trailing(text)
    if String.ends_with?(text, [".", "?", "!"]), do: text, else: text <> "."
  end
end
