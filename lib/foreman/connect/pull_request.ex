defmodule Foreman.Connect.PullRequest do
  @moduledoc false

  # A number or a branch name alone does not identify a pull request. Anchor
  # discovery to the worktree's origin, then use that repository explicitly.
  @slug ~r/\A[A-Za-z0-9][A-Za-z0-9-]*\/(?!\.{1,2}\z)[A-Za-z0-9_.-]+\z/
  @repository ~r/\A(?:https:\/\/github\.com\/|git@github\.com:|ssh:\/\/git@github\.com\/)([^\s]+)\z/
  @fields "number,url,state,baseRefName,headRefName,headRefOid,isCrossRepository,mergeCommit"

  def discover(run, workspace) do
    %{"branch" => branch, "base_commit" => base} = workspace

    with {:ok, remote} <- run.("git", ["config", "--local", "--get-all", "remote.origin.url"]),
         {:ok, repo} <- repository(remote),
         {:ok, pulls} <-
           json(run, [
             "pr",
             "list",
             "--repo",
             "github.com/#{repo}",
             "--state",
             "open",
             "--head",
             branch,
             "--json",
             @fields
           ]),
         {:ok, target} <- select(pulls, repo, branch) do
      case target do
        nil -> no_pull(run, branch, base)
        target -> ready(run, branch, target)
      end
    end
  end

  def check(run, branch, target, answer, permit) do
    case answer["outcome"] do
      outcome when outcome in ~w(approved out_of_date merged) ->
        with {:ok, current, state} <- view(run, branch, target) do
          check_head(run, branch, target, current, state, outcome, permit)
        end

      outcome ->
        {:error, "Merge approval ended with #{outcome}; no merge was attempted."}
    end
  end

  def verify(run, branch, target) do
    case view(run, branch, target) do
      {:ok, ^target, "MERGED"} -> :merged
      {:ok, _, _} -> {:error, "GitHub did not confirm a merge of the approved head."}
      {:error, reason} -> {:verify_later, reason}
    end
  end

  defp check_head(_run, _branch, target, target, "MERGED", outcome, _permit)
       when outcome in ~w(approved merged), do: :merged

  defp check_head(run, branch, target, current, "OPEN", outcome, permit) do
    cond do
      outcome == "merged" ->
        {:error, "Docket reported a merge, but GitHub did not confirm it."}

      current != target ->
        ready(run, branch, current)

      outcome == "approved" ->
        with {:ask, ^target} <- ready(run, branch, target), :ok <- permit.() do
          merge(run, branch, target)
        end

      true ->
        {:error, "The approval is out of date; no merge was attempted."}
    end
  end

  defp check_head(_run, _branch, _target, _current, _state, _outcome, _permit),
    do: {:error, "GitHub did not confirm an open pull request or a merge of the approved head."}

  defp merge(run, branch, target) do
    # `gh pr merge` can enqueue even without --auto: in cli/cli's
    # shouldAddToMergeQueue branch, `payload.auto = true`. The direct merge
    # endpoint checks sha at the write and cannot enable auto-merge.
    with {:ok, _} <-
           run.("gh", [
             "api",
             "--hostname",
             "github.com",
             "--method",
             "PUT",
             "repos/#{target["repo"]}/pulls/#{target["number"]}/merge",
             "-f",
             "sha=#{target["commit"]}",
             "-f",
             "merge_method=merge"
           ]) do
      verify(run, branch, target)
    end
  end

  defp ready(run, branch, target) do
    with {:ok, head} <- run.("git", ["symbolic-ref", "--quiet", "HEAD"]),
         true <- String.trim(head) == "refs/heads/#{branch}",
         {:ok, pin} <- run.("git", ["rev-parse", "--verify", "HEAD^{commit}"]),
         true <- String.trim(pin) == target["commit"] do
      {:ask, target}
    else
      false -> {:error, "The pull request head does not match the run's worktree HEAD."}
      {:error, _} = error -> error
    end
  end

  defp no_pull(run, branch, base) do
    args = ["--no-replace-objects", "merge-base", "--is-ancestor", "refs/heads/#{branch}", base]

    case run.("git", args) do
      {:ok, _} ->
        :done

      {:error, _} ->
        {:error,
         "No open pull request was found and Foreman could not confirm the branch has no unmerged commits."}
    end
  end

  defp view(run, branch, target) do
    with {:ok, entry} <-
           json(run, [
             "pr",
             "view",
             to_string(target["number"]),
             "--repo",
             "github.com/#{target["repo"]}",
             "--json",
             @fields
           ]),
         {:ok, current, state} <- parse(entry, target["repo"], branch),
         true <- Map.delete(current, "commit") == Map.delete(target, "commit") do
      state =
        if state == "MERGED" and not merge_commit?(entry["mergeCommit"]),
          do: :unconfirmed,
          else: state

      {:ok, current, state}
    else
      false -> {:error, "GitHub returned a different pull request."}
      {:error, _} = error -> error
    end
  end

  defp select([], _repo, _branch), do: {:ok, nil}

  defp select([entry], repo, branch) do
    case parse(entry, repo, branch) do
      {:ok, target, "OPEN"} -> {:ok, target}
      {:ok, _, _} -> {:error, "GitHub did not return an open pull request."}
      {:error, _} = error -> error
    end
  end

  defp select(_, _repo, _branch),
    do: {:error, "Expected a single open pull request for the run branch."}

  defp parse(
         %{
           "number" => number,
           "url" => url,
           "state" => state,
           "baseRefName" => "main",
           "headRefName" => branch,
           "headRefOid" => pin,
           "isCrossRepository" => false
         },
         repo,
         branch
       )
       when is_integer(number) and number > 0 and is_binary(url) and is_binary(pin) and
              state in ~w(OPEN CLOSED MERGED) do
    target = %{"repo" => repo, "number" => number, "url" => url, "commit" => pin}

    if valid_target?(target) do
      {:ok, target, state}
    else
      {:error, "GitHub returned an invalid pull request URL or head."}
    end
  end

  defp parse(_, _, _),
    do:
      {:error, "The pull request must be from the run branch into main in its origin repository."}

  def valid_target?(%{"repo" => repo, "number" => number, "url" => url, "commit" => pin} = target)
      when is_binary(repo) and is_integer(number) and number > 0 and is_binary(url) and
             is_binary(pin) and map_size(target) == 4 do
    Regex.match?(@slug, repo) and
      String.downcase(url) == "https://github.com/#{String.downcase(repo)}/pull/#{number}" and
      valid_oid?(pin)
  end

  def valid_target?(_), do: false

  defp merge_commit?(%{"oid" => oid}), do: valid_oid?(oid)
  defp merge_commit?(_), do: false

  defp valid_oid?(oid),
    do: is_binary(oid) and Regex.match?(~r/\A(?:[a-f0-9]{40}|[a-f0-9]{64})\z/, oid)

  defp repository(output) do
    with [_, path] <- Regex.run(@repository, String.trim(output)),
         repo = String.replace_suffix(path, ".git", ""),
         true <- Regex.match?(@slug, repo) do
      {:ok, repo}
    else
      _ -> {:error, "Foreman could not identify a GitHub repository from the worktree's origin."}
    end
  end

  defp json(run, args) do
    with {:ok, output} <- run.("gh", args) do
      case JSON.decode(output) do
        {:ok, _} = parsed -> parsed
        _ -> {:error, "Could not read GitHub's pull request response."}
      end
    end
  end
end
