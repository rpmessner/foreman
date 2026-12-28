defmodule Foreman.Agent.BranchFacts do
  @moduledoc "Supplies the facts foreman checks before declaring a run done without merging."

  @callback check(workspace :: map()) ::
              {:ok, %{unmerged_commits?: boolean(), open_pull_request?: boolean()}}
              | {:error, :git | :github}
end

defmodule Foreman.Agent.BranchFacts.GitHub do
  @moduledoc "Checks the recorded branch against its pinned base and queries GitHub from its worktree."
  @behaviour Foreman.Agent.BranchFacts

  @impl true
  def check(%{"worktree" => dir, "branch" => branch, "base_commit" => base}) do
    with {:ok, unmerged?} <- unmerged(dir, branch, base),
         {:ok, open?} <- open_pull_request(dir, branch) do
      {:ok, %{unmerged_commits?: unmerged?, open_pull_request?: open?}}
    end
  end

  defp unmerged(dir, branch, base) do
    # If the run's tip is an ancestor of the starting base, it has no commits of its own.
    tip = "refs/heads/" <> branch
    args = ["--no-replace-objects", "merge-base", "--is-ancestor", tip, base]

    case System.cmd("git", args, cd: dir, stderr_to_stdout: true) do
      {_, 0} -> {:ok, false}
      {_, 1} -> {:ok, true}
      _ -> {:error, :git}
    end
  rescue
    ErlangError -> {:error, :git}
  end

  defp open_pull_request(dir, branch) do
    args = ["pr", "list", "--state", "open", "--head", branch, "--json", "number", "--limit", "1"]
    env = [{"GH_PROMPT_DISABLED", "1"}, {"GH_NO_UPDATE_NOTIFIER", "1"}, {"GH_REPO", nil}]

    with {output, 0} <- System.cmd("gh", args, cd: dir, env: env, stderr_to_stdout: true),
         {:ok, pulls} when is_list(pulls) <- JSON.decode(output) do
      {:ok, pulls != []}
    else
      _ -> {:error, :github}
    end
  rescue
    ErlangError -> {:error, :github}
  end
end
