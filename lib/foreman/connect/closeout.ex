defmodule Foreman.Connect.Closeout do
  @moduledoc false

  alias Foreman.Connect.Runner

  @declaration ".agents/closeout.toml"
  @install_timeout 30 * 60_000
  @status ["status", "--porcelain=v1", "--untracked-files=all", "--ignore-submodules=none"]

  def declaration(opts, checkout, oid) do
    git = git(opts, checkout)
    args = ["ls-tree", "--full-tree", oid, "--", @declaration]
    list = git.(args)

    entry =
      case list do
        {:ok, _} ->
          list

        {:error, _} ->
          with {:ok, _} <-
                 git.(["fetch", "--no-tags", "--no-write-fetch-head", "--refmap=", "origin", oid]) do
            git.(args)
          end
      end

    case entry do
      {:ok, ""} ->
        {:ok, nil}

      {:ok, line} ->
        read_blob(git, String.split(line))

      {:error, reason} ->
        {:error, "Could not read the install declaration at the merged commit: #{reason}"}
    end
  end

  defp read_blob(git, [mode, "blob", oid, @declaration]) when mode in ~w(100644 100755) do
    with {:ok, text} <- git.(["cat-file", "blob", oid]),
         {:ok, %{"target" => target, "install" => install} = doc} when map_size(doc) == 2 <-
           TomlElixir.decode(text, spec: :"1.0.0"),
         true <- is_binary(target) and is_binary(install) and not String.contains?(install, <<0>>) do
      {:ok, if(String.trim(target) == "" or String.trim(install) == "", do: nil, else: install)}
    else
      _ -> {:error, "Invalid #{@declaration}: expected only target and install strings."}
    end
  end

  defp read_blob(_git, _entry), do: {:error, "#{@declaration} is not a regular file."}

  def install(opts, checkout, oid, command) do
    git = git(opts, checkout)

    with :ok <- advance(git, oid) do
      case Runner.shell(opts, checkout, command, @install_timeout) do
        :ok -> :ok
        {:error, reason} -> {:error, "Install #{reason}"}
      end
    end
  end

  defp advance(git, oid) do
    with {:ok, "refs/heads/main\n"} <- git.(["symbolic-ref", "--quiet", "HEAD"]),
         {:ok, ""} <- git.(@status),
         {:ok, _} <- git.(["merge-base", "--is-ancestor", "HEAD", oid]),
         {:ok, _} <-
           git.([
             "-c",
             "core.hooksPath=/dev/null",
             "merge",
             "--ff-only",
             "--no-autostash",
             "--no-overwrite-ignore",
             oid
           ]),
         {:ok, head} <- git.(["rev-parse", "HEAD"]),
         true <- String.trim(head) == oid do
      :ok
    else
      {:error, reason} ->
        {:error, "Could not fast-forward the project checkout for install: #{reason}"}

      _ ->
        {:error,
         "Install requires a clean project checkout on main at the merged commit or an ancestor."}
    end
  end

  defp git(opts, checkout), do: &Runner.run(opts, checkout, "git", ["--no-replace-objects" | &1])
end
