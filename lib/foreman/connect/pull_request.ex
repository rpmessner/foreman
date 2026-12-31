defmodule Foreman.Connect.PullRequest do
  @moduledoc false

  # A number or a branch name alone does not identify a pull request. Anchor
  # discovery to the worktree's origin, then use that repository explicitly.
  @slug ~r/\A[A-Za-z0-9][A-Za-z0-9-]*\/(?!\.{1,2}\z)[A-Za-z0-9_.-]+\z/
  @repository ~r/\A(?:https:\/\/github\.com\/|git@github\.com:|ssh:\/\/git@github\.com\/)([^\s]+)\z/
  @fields "number,url,state,baseRefName,headRefName,headRefOid,isCrossRepository,mergeCommit"
  @readback_attempts 3
  @pending_readback "GitHub did not yet confirm a merge of the approved head. Check the pull request and run `foreman done` again."

  def discover(run, workspace), do: discover(run, workspace, false)

  defp discover(run, workspace, previously_approved?) do
    %{"branch" => branch, "base_commit" => base} = workspace
    branches = {branch, Foreman.Runs.base_branch(workspace)}

    with {:ok, repo} <- origin_repository(run),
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
         {:ok, target} <- select(pulls, repo, branches) do
      case target do
        nil when not previously_approved? ->
          no_pull(run, branch, base)

        nil ->
          {:error,
           "The approved pull request closed without a merge. Open a new pull request for this branch."}

        target ->
          ready(run, branches, target)
      end
    end
  end

  def origin_repository(run) do
    with {:ok, remote} <- run.("git", ["config", "--local", "--get-all", "remote.origin.url"]),
         do: repository(remote)
  end

  def records_target(run, {branch, _} = branches, pin) do
    with {:ok, repo} <- origin_repository(run),
         {:ok, pulls} <-
           json(run, [
             "pr",
             "list",
             "--repo",
             "github.com/#{repo}",
             "--state",
             "all",
             "--head",
             branch,
             "--json",
             @fields
           ]),
         true <- is_list(pulls) do
      case Enum.filter(pulls, &match?(%{"headRefOid" => ^pin}, &1)) do
        [] ->
          {:ok, repo, nil, nil}

        [entry] ->
          with {:ok, target, state} <- parse(entry, repo, branches),
               do: {:ok, repo, target, state}

        _ ->
          {:error, "Multiple pull requests match the records commit."}
      end
    else
      false -> {:error, "GitHub returned an invalid records pull list."}
      error -> error
    end
  end

  def check_records(run, branch, target, delay, permit) do
    case view(run, branch, target) do
      {:ok, ^target, "OPEN"} ->
        dispatch_merge(run, branch, target, delay, permit)

      {:ok, ^target, {:merged, oid}} ->
        {:merged, target["commit"], oid}

      {:ok, ^target, :unconfirmed} ->
        verify(run, branch, target, delay)

      {:ok, _, _} ->
        {:error, "The records pull request is no longer open at the approved head."}

      error ->
        error
    end
  end

  def close_records(run, branch, target) do
    case view(run, branch, target) do
      {:ok, _, "OPEN"} ->
        case run.("gh", [
               "pr",
               "close",
               to_string(target["number"]),
               "--repo",
               "github.com/#{target["repo"]}"
             ]) do
          {:ok, _} -> :ok
          error -> error
        end

      {:ok, _, _} ->
        :ok

      error ->
        error
    end
  end

  def resume(run, workspace, target, delay) do
    branch = {workspace["branch"], Foreman.Runs.base_branch(workspace)}

    case view(run, branch, target) do
      {:ok, ^target, {:merged, oid}} ->
        {:merged, target["commit"], oid}

      {:ok, ^target, :unconfirmed} ->
        retry_pending(run, branch, target, delay, @readback_attempts)

      {:ok, current, "OPEN"} ->
        ready(run, branch, current)

      {:ok, _, "CLOSED"} ->
        discover(run, workspace, true)

      {:ok, _, _} ->
        {:error, "GitHub did not confirm a merge of the approved head."}

      {:error, _} = error ->
        error
    end
  end

  def check(run, branch, target, answer, delay, permit) do
    case answer["outcome"] do
      "merged" ->
        verify(run, branch, target, delay)

      outcome when outcome in ~w(approved out_of_date) ->
        with {:ok, current, state} <- view(run, branch, target) do
          check_head(run, branch, target, current, state, outcome, delay, permit)
        end

      outcome ->
        {:error, "Merge approval ended with #{outcome}; no merge was attempted."}
    end
  end

  # A successful write, or a crash after granting permission to write, can
  # be followed by a stale read. Retry reads only. An unknown write might
  # never have happened, so return control after two delayed reads.
  def verify(run, branch, target, delay),
    do: verify(run, branch, target, delay, @readback_attempts)

  defp verify(run, branch, target, delay, attempts) do
    case view(run, branch, target) do
      {:ok, ^target, {:merged, oid}} ->
        {:merged, target["commit"], oid}

      {:ok, ^target, state} when state in ["OPEN", :unconfirmed] ->
        retry_pending(run, branch, target, delay, attempts)

      {:error, reason} ->
        retry_readback(run, branch, target, delay, attempts, reason)

      {:ok, _, _} ->
        {:error, "GitHub did not confirm a merge of the approved head."}
    end
  end

  defp retry_pending(run, branch, target, delay, attempts),
    do: retry_readback(run, branch, target, delay, attempts, @pending_readback)

  defp retry_readback(_run, _branch, _target, _delay, 1, reason), do: {:error, reason}

  defp retry_readback(run, branch, target, delay, attempts, _reason) do
    receive do
    after
      delay -> verify(run, branch, target, delay, attempts - 1)
    end
  end

  defp check_head(_run, _branch, target, target, {:merged, oid}, "approved", _delay, _permit),
    do: {:merged, target["commit"], oid}

  defp check_head(run, branch, target, target, :unconfirmed, "approved", delay, _permit),
    do: retry_pending(run, branch, target, delay, @readback_attempts)

  defp check_head(run, branch, target, current, "OPEN", outcome, delay, permit) do
    cond do
      current != target ->
        ready(run, branch, current)

      outcome == "approved" ->
        with {:ask, ^target} <- ready(run, branch, target) do
          case dispatch_merge(run, branch, target, delay, permit) do
            {:error, reason} ->
              if String.ends_with?(reason, "gh: Pull Request is not mergeable (HTTP 405)"),
                do: {:conflict, reason},
                else: {:error, reason}

            result ->
              result
          end
        end

      true ->
        {:error, "The approval is out of date; no merge was attempted."}
    end
  end

  defp check_head(_run, _branch, _target, _current, _state, _outcome, _delay, _permit),
    do: {:error, "GitHub did not confirm an open pull request or a merge of the approved head."}

  defp dispatch_merge(run, branch, target, delay, permit) do
    # Work and records pulls both write the same remote repository. Take the
    # lock before persisting dispatch so a waiting run is still safe to resume.
    key = {__MODULE__, String.downcase(target["repo"])}

    :global.trans(
      {key, self()},
      fn ->
        with :ok <- permit.(), do: merge(run, branch, target, delay)
      end,
      [node()]
    )
  end

  defp merge(run, branch, target, delay) do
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
      verify(run, branch, target, delay)
    end
  end

  def run_checks(_run, _workspace, _pin, [], _check, _report), do: :ok

  def run_checks(run, %{"branch" => branch}, pin, checks, check, report) do
    clean_pin = fn ->
      with {:ok, ""} <-
             run.("git", [
               "status",
               "--porcelain=v1",
               "--untracked-files=all",
               "--ignore-submodules=none"
             ]),
           :ok <- matching_head(run, branch, pin) do
        :ok
      else
        {:ok, _} -> {:error, "Merge checks require a clean worktree."}
        error -> error
      end
    end

    Enum.reduce_while(checks, clean_pin.(), fn
      command, :ok ->
        report.(command, :started)
        result = with :ok <- check.(command), do: clean_pin.()
        report.(command, if(result == :ok, do: :passed, else: :failed))
        if result == :ok, do: {:cont, :ok}, else: {:halt, result}

      _command, error ->
        {:halt, error}
    end)
  end

  defp ready(run, {branch, _}, target) do
    with :ok <- matching_head(run, branch, target["commit"]), do: {:ask, target}
  end

  defp matching_head(run, branch, commit) do
    with {:ok, head} <- run.("git", ["symbolic-ref", "--quiet", "HEAD"]),
         true <- String.trim(head) == "refs/heads/#{branch}",
         {:ok, pin} <- run.("git", ["rev-parse", "--verify", "HEAD^{commit}"]),
         true <- String.trim(pin) == commit do
      :ok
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

      {:error, reason} ->
        {:error,
         "No open pull request was found and Foreman could not confirm the branch has no unmerged commits. #{reason}"}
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
      state = if state == "MERGED", do: merged_state(entry["mergeCommit"]), else: state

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
           "baseRefName" => base,
           "headRefName" => branch,
           "headRefOid" => pin,
           "isCrossRepository" => false
         },
         repo,
         {branch, base}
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

  defp parse(_, _, {_, base}),
    do:
      {:error,
       "The pull request must be from the run branch into #{base} in its origin repository."}

  def valid_target?(%{"repo" => repo, "number" => number, "url" => url, "commit" => pin} = target)
      when is_binary(repo) and is_integer(number) and number > 0 and is_binary(url) and
             is_binary(pin) and map_size(target) == 4 do
    Regex.match?(@slug, repo) and
      String.downcase(url) == "https://github.com/#{String.downcase(repo)}/pull/#{number}" and
      valid_oid?(pin)
  end

  def valid_target?(_), do: false

  defp merged_state(%{"oid" => oid}),
    do: if(valid_oid?(oid), do: {:merged, oid}, else: :unconfirmed)

  defp merged_state(_), do: :unconfirmed

  def valid_oid?(oid),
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
