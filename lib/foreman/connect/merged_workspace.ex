defmodule Foreman.Connect.MergedWorkspace do
  @moduledoc false

  alias Foreman.Connect.Runner

  def remove(opts, record) do
    %{"worktree" => path, "branch" => branch} = record["workspace"]
    repo = Path.expand(record["execution"]["offer"]["checkout"])
    ref = "refs/heads/#{branch}"
    pin = record["last_outcome"]["commit"]
    git = &Runner.run(opts, repo, "git", &1)

    with {:ok, tip} <- branch_tip(git, ref),
         :ok <- merged_tip(git, tip, pin),
         :ok <- remove_tree(git, opts, path, ref, tip),
         :ok <- remove_branch(git, ref, tip) do
      :ok
    end
  end

  defp branch_tip(git, ref) do
    with {:ok, output} <- git.(["for-each-ref", "--format=%(refname) %(objectname)", ref]) do
      case Enum.find_value(String.split(output, "\n"), fn line ->
             case String.split(line, " ", parts: 2) do
               [^ref, oid] -> oid
               _ -> nil
             end
           end) do
        nil -> {:ok, nil}
        tip -> {:ok, tip}
      end
    end
  end

  defp merged_tip(_git, nil, _pin), do: :ok

  defp merged_tip(git, tip, pin) do
    with {:ok, base} <- git.(["--no-replace-objects", "merge-base", tip, pin]) do
      if String.trim(base) == tip,
        do: :ok,
        else: {:error, "The local branch has commits outside the merged head."}
    end
  end

  defp remove_tree(git, opts, path, ref, tip) do
    with {:ok, entries} <- worktrees(git) do
      case Enum.find(entries, &(List.first(&1) == "worktree #{path}")) do
        nil ->
          case File.lstat(path) do
            {:error, :enoent} -> :ok
            _ -> {:error, "The path is not the registered run worktree."}
          end

        entry ->
          with true <- tip && "HEAD #{tip}" in entry && "branch #{ref}" in entry,
               {:ok, ""} <-
                 Runner.run(opts, path, "git", [
                   "status",
                   "--porcelain=v1",
                   "--untracked-files=all",
                   "--ignored=matching",
                   "--ignore-submodules=none"
                 ]),
               {:ok, _} <- git.(["worktree", "remove", "--", path]) do
            :ok
          else
            {:ok, _} -> {:error, "The worktree has uncommitted changes."}
            {:error, _} = error -> error
            _ -> {:error, "The worktree no longer matches the run branch and its tip."}
          end
      end
    end
  end

  defp remove_branch(_git, _ref, nil), do: :ok

  defp remove_branch(git, ref, tip) do
    with {:ok, entries} <- worktrees(git),
         false <- Enum.any?(entries, &("branch #{ref}" in &1)),
         {:ok, _} <- git.(["update-ref", "-d", ref, tip]) do
      :ok
    else
      true -> {:error, "The local branch is checked out in another worktree."}
      {:error, _} = error -> error
    end
  end

  defp worktrees(git) do
    with {:ok, listing} <- git.(["worktree", "list", "--porcelain", "-z"]) do
      {:ok, listing |> String.split(<<0, 0>>, trim: true) |> Enum.map(&String.split(&1, <<0>>))}
    end
  end
end
