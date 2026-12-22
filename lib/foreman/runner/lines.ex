defmodule Foreman.Runner.Lines do
  @moduledoc "Terminal lines for runner observations and successful effects."

  def stage(opts, repo, ticket, from, to, reason),
    do: emit(opts, repo, ticket, "#{from} → #{to} (#{reason})")

  def hold(opts, repo, ticket, cause, reason),
    do: emit(opts, repo, ticket, "HOLD #{cause}: #{reason}")

  def recovery_notice(opts, repo, ticket, text),
    do: emit(opts, repo, ticket, "RECOVERY refused: #{text}")

  def pending_instruction(opts, repo, ticket, id, :held),
    do: emit(opts, repo, ticket, "instruction #{id} pending: build is held")

  def pending_instruction(opts, repo, ticket, id, :waiting),
    do: emit(opts, repo, ticket, "instruction #{id} pending: Go pickup deferred")

  def agent(opts, repo, ticket, worker, address),
    do: emit(opts, repo, ticket, "AGENT #{worker} #{address}")

  def question_ignored(opts, repo, ticket, reason),
    do: emit(opts, repo || "runner", ticket || "?", "QUESTION ignored: #{reason}")

  def pr(opts, repo, ticket, url), do: emit(opts, repo, ticket, "PR #{url}")

  def watch_issue(opts, repo, ticket, action, reason),
    do: emit(opts, repo, ticket, "WATCH #{action} failed: #{reason}")

  def output(opts, line), do: Keyword.get(opts, :output, &IO.puts/1).(line)

  defp emit(opts, repo, ticket, detail) do
    time = Keyword.get(opts, :clock, &DateTime.utc_now/0).() |> Calendar.strftime("%H:%M:%S")
    line = "#{time} #{Path.basename(repo)} #{ticket} #{detail}"
    output(opts, String.replace(line, ~r/[\x00-\x1f\x7f-\x{009f}]/u, " "))
  end
end
