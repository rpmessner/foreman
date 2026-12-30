defmodule Foreman.SavedRunsCommand do
  @moduledoc false

  alias Foreman.{RunCommand, Runs}
  alias Foreman.Connect.{MergeGate, Runner}
  alias Foreman.FactorySpec.Check

  def main(args) do
    case RunCommand.settings(System.user_home!(), System.get_env()) do
      {:ok, settings} -> run(args, settings.runs, [])
      error -> error
    end
    |> case do
      {:ok, lines} -> Enum.each(lines, &IO.puts(Check.one_line(&1)))
      {:usage, sentence} -> fail(sentence, 2)
      {:error, sentence} -> fail(sentence, 1)
    end
  end

  def run(["runs"], folder, opts) do
    with {:ok, records, problems, ended} <- saved(folder) do
      runner = Keyword.get(opts, :runner, [])
      cwd = File.cwd!()

      lines =
        for {run, record} <- Enum.sort(records) do
          status = if Runs.filename(run) in ended, do: "ended", else: record["status"]
          stage = if record["stage"] == [], do: "none", else: Enum.join(record["stage"], "/")
          workspace = workspace(record)

          "#{run} | ticket=#{record["ticket"]} | state=#{status} | stage=#{stage}" <>
            " | worktree=#{describe_tree(workspace["worktree"])}" <>
            " | terminals=#{describe_terminals(runner, cwd, record)}"
        end

      damaged =
        for %{file: file, reason: reason} <- problems do
          state = if file in ended, do: "ended (unreadable)", else: "unreadable"
          "#{file} | state=#{state} (#{reason})"
        end

      case lines ++ damaged do
        [] -> {:ok, ["No saved runs."]}
        entries -> {:ok, entries}
      end
    end
  end

  def run(["end-run", handle, reason], folder, opts) do
    if String.valid?(reason) and String.trim(reason) != "" do
      result =
        RunCommand.with_lock(
          fn -> end_saved(folder, handle, reason, Keyword.get(opts, :runner, [])) end,
          opts[:lock_address]
        )

      case result do
        {:error, :already_running} -> {:error, "Stop foreman run before ending a saved run."}
        other -> other
      end
    else
      {:error, "Give a reason for ending the saved run."}
    end
  end

  def run(["runs" | _], _folder, _opts), do: {:usage, "Usage: foreman runs"}
  def run(_, _folder, _opts), do: {:usage, "Usage: foreman end-run <run-id> <reason>"}

  defp end_saved(folder, handle, reason, runner) do
    with {:ok, records, problems, ended} <- saved(folder),
         {:ok, file, record} <- resolve(handle, records, problems),
         :ok <- unfinished(handle, file, record, ended),
         :ok <- end_terminals(runner, record) do
      case Runs.mark_ended(folder, file, reason) do
        :ok -> {:ok, ["Ended saved run #{handle}." | left_behind(record)]}
        {:error, error} -> {:error, "Could not mark #{handle} ended: #{inspect(error)}."}
      end
    end
  end

  defp saved(folder) do
    case Runs.saved(folder) do
      {:error, reason} ->
        {:error, "Could not read saved runs in #{folder}: #{:file.format_error(reason)}."}

      result ->
        result
    end
  end

  defp resolve(handle, records, problems) do
    cond do
      record = records[handle] -> {:ok, Runs.filename(handle), record}
      Enum.any?(problems, &(&1.file == handle)) -> {:ok, handle, nil}
      true -> {:error, "No saved run named #{handle}."}
    end
  end

  defp unfinished(handle, file, record, ended) do
    if file in ended or record["status"] == "finished",
      do: {:error, "Saved run #{handle} is already finished."},
      else: :ok
  end

  defp end_terminals(_runner, nil), do: :ok

  defp end_terminals(runner, record) do
    cwd = File.cwd!()

    with {:ok, terminals} <- Runner.saved_terminals(runner, cwd, record),
         {:ok, live} <- live_terminals(runner, cwd, terminals),
         :ok <- Runner.check_saved_terminal_children(runner, cwd, live, terminals),
         :ok <- Runner.end_terminals(runner, live, cwd) do
      :ok
    else
      {:error, sentence} -> {:error, "The saved run was not marked ended. #{sentence}"}
    end
  end

  defp live_terminals(runner, cwd, terminals) do
    Enum.reduce_while(terminals, {:ok, []}, fn terminal, {:ok, live} ->
      case Runner.terminal_status(runner, cwd, terminal) do
        :live -> {:cont, {:ok, [terminal | live]}}
        :ended -> {:cont, {:ok, live}}
        _ -> {:halt, {:error, "Could not confirm whether Herdr terminal #{terminal} is live."}}
      end
    end)
  end

  defp describe_tree(nil), do: "none recorded"

  defp describe_tree(path) do
    state =
      case File.stat(path) do
        {:ok, %{type: :directory}} -> "present"
        {:ok, _} -> "not a directory"
        {:error, reason} when reason in [:enoent, :enotdir] -> "missing"
        {:error, _} -> "unknown"
      end

    "#{state} (#{path})"
  end

  defp describe_terminals(runner, cwd, record) do
    case Runner.saved_terminals(runner, cwd, record) do
      {:ok, []} -> "none recorded"
      {:ok, terminals} -> Enum.map_join(terminals, ", ", &describe_terminal(runner, cwd, &1))
      {:error, _} -> "unknown (could not check the interrupted launch)"
    end
  end

  defp describe_terminal(runner, cwd, terminal) do
    status =
      case Runner.terminal_status(runner, cwd, terminal) do
        :live -> "live"
        :ended -> "ended or missing"
        _ -> "unknown"
      end

    "#{terminal} (#{status})"
  end

  defp workspace(record), do: record["workspace"] || record["launch"]["workspace"]

  defp left_behind(nil) do
    [
      "The saved file was unreadable; no terminals, worktree, branch or pull request could be identified.",
      "Docket was not notified. If Docket still holds the run, end it separately with docket connect end."
    ]
  end

  defp left_behind(record) do
    workspace = workspace(record)
    url = record["merge"]["target"]["url"] || MergeGate.approval_target(record)["url"]

    [
      {"Left worktree", workspace["worktree"]},
      {"Left branch", workspace["branch"]},
      {"Left pull request", url}
    ]
    |> Enum.flat_map(fn {label, value} -> if value, do: ["#{label}: #{value}"], else: [] end)
    |> Kernel.++([
      "Docket was not notified. If Docket still holds #{record["run"]}, end it separately with docket connect end."
    ])
  end

  defp fail(sentence, status) do
    IO.puts(:stderr, Check.one_line(sentence))
    System.halt(status)
  end
end
