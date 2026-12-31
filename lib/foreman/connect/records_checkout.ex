defmodule Foreman.Connect.RecordsCheckout do
  @moduledoc false
  import Bitwise
  alias Foreman.Connect.{Closeout, Records, RecordsGate}

  def sync(opts, record, excluded) do
    ws = Records.workspace(record)
    %{"pin" => pin, "merged" => merged} = RecordsGate.gate(record)
    git = Records.git(opts, ws.checkout)

    with {:ok, _} <-
           git.(["fetch", "--no-tags", "--no-write-fetch-head", "--refmap=", "origin", merged]),
         {:ok, _} <- git.(["merge-base", "--is-ancestor", pin, merged]),
         :ok <- Closeout.ready_to_advance(opts, ws.checkout, ws.base, merged, "records"),
         {:ok, head} <- git.(["rev-parse", "HEAD"]) do
      if String.trim(head) == merged do
        {:ok, merged}
      else
        with :ok <- tidy(opts, ws, pin, merged, String.trim(head), excluded),
             :ok <- Closeout.advance(opts, ws.checkout, ws.base, merged, "records"),
             do: {:ok, merged},
             else: ({:error, reason} -> sync_error(reason))
      end
    else
      {:error, reason} -> sync_error(reason)
    end
  end

  defp sync_error(reason),
    do: {:error, "Records merged. Could not fast-forward the project checkout: #{reason}"}

  defp tidy(opts, ws, pin, merged, head, excluded) do
    git = Records.git(opts, ws.checkout)

    with {:ok, paths} <- Records.changes(opts, ws.checkout, pin),
         {:ok, dir} <- git.(["rev-parse", "--absolute-git-dir"]) do
      parked = Path.join(String.trim_trailing(dir, "\n"), "foreman-records-#{ws.token}")

      problems =
        for path <- paths,
            result = tidy_file(opts, ws.checkout, parked, git, path, pin, merged, head, excluded),
            {:error, reason} <- [result],
            do: "#{inspect(path)}: #{reason}"

      if problems == [], do: :ok, else: {:error, Enum.join(problems, "; ")}
    end
  end

  defp tidy_file(opts, checkout, parked, git, path, pin, merged, head, excluded) do
    file = Path.join(checkout, path)
    backup = backup_path(parked, path)

    with :yes <- Records.included(opts, checkout, path),
         false <- Records.owner(path) in excluded,
         {:ok, ""} <- git.(["diff", "--cached", "--name-only", "--", path]),
         {:ok, {mode, oid} = entry} <- entry(git, pin, path),
         {:ok, ^entry} <- entry(git, merged, path),
         {:ok, bytes} <- git.(["cat-file", "blob", oid]),
         {:ok, previous} <- previous(git, head, path),
         true <- safe_parents?(checkout, path) do
      case File.lstat(backup) do
        {:ok, _} ->
          restore(file, backup, bytes, mode, previous)

        {:error, :enoent} ->
          case read(checkout, path) do
            {:ok, ^bytes, ^mode} ->
              with :ok <- make_dir(parked),
                   :ok <- File.rename(file, backup) do
                restore(file, backup, bytes, mode, previous)
              end

            _ ->
              {:error, "the local file no longer matches the published record; left it alone"}
          end

        error ->
          error
      end
    else
      {:error, reason} -> {:error, reason}
      _ -> {:error, "the file is no longer eligible for synchronization; left it alone"}
    end
    |> case do
      {:error, reason} -> {:error, "#{reason}; if parked, recover from #{backup}"}
      :ok -> :ok
    end
  end

  defp previous(git, head, path) do
    case entry(git, head, path) do
      {:ok, nil} ->
        {:ok, nil}

      {:ok, {mode, oid}} ->
        with {:ok, bytes} <- git.(["cat-file", "--filters", "--path=#{path}", oid]),
             do: {:ok, {mode, bytes}}

      error ->
        error
    end
  end

  defp entry(git, commit, path) do
    with {:ok, output} <- git.(["ls-tree", "-z", "--full-tree", commit, "--", path]) do
      case :binary.split(output, "\t") do
        [""] ->
          {:ok, nil}

        [metadata, name] when name == path <> <<0>> ->
          case String.split(metadata) do
            [mode, "blob", oid] when mode in ~w(100644 100755) -> {:ok, {mode, oid}}
            _ -> :skip
          end

        _ ->
          :skip
      end
    end
  end

  defp restore(file, backup, bytes, mode, previous) do
    # Recheck after the atomic move: a writer may have replaced the file since
    # the first read. Reinstall with link (no clobber), never rename over it.
    case read_file(backup) do
      {:ok, ^bytes, ^mode} ->
        restore_previous(file, backup <> ".base", previous)

      _ ->
        case File.ln(backup, file) do
          :ok ->
            File.rm(backup)
            {:error, "the file changed before it could be parked; put the new bytes back"}

          {:error, :eexist} ->
            {:error, "The records file was replaced during synchronization"}

          error ->
            error
        end
    end
  end

  defp restore_previous(file, _temp, nil) do
    if File.lstat(file) == {:error, :enoent},
      do: :ok,
      else: {:error, "the file was recreated while parked; left the new copy alone"}
  end

  defp restore_previous(file, temp, {mode, bytes}) do
    temp = temp <> "-#{hash(bytes)}"

    with :ok <- stage_previous(temp, mode, bytes) do
      case File.ln(temp, file) do
        :ok ->
          :ok

        {:error, :eexist} ->
          if same_file?(file, temp),
            do: :ok,
            else: {:error, "the file was replaced while parked; left the new copy alone"}

        error ->
          error
      end
    end
  end

  defp stage_previous(temp, mode, bytes) do
    case File.write(temp, bytes, [:exclusive]) do
      :ok ->
        File.chmod(temp, if(mode == "100755", do: 0o755, else: 0o644))

      {:error, :eexist} ->
        if read_file(temp) == {:ok, bytes, mode},
          do: :ok,
          else: {:error, "the restored copy was edited; left it alone"}

      error ->
        error
    end
  end

  defp same_file?(a, b) do
    with {:ok, %{type: :regular, inode: inode, major_device: device}} <- File.lstat(a),
         {:ok, %{type: :regular, inode: ^inode, major_device: ^device}} <- File.lstat(b),
         do: true,
         else: (_ -> false)
  end

  def retire(opts, record) do
    ws = Records.workspace(record)
    %{"pin" => pin, "merged" => merged} = gate = RecordsGate.gate(record)
    git = Records.git(opts, ws.checkout)

    with {:ok, paths} <- Records.changes(opts, ws.checkout, pin),
         {:ok, dir} <- git.(["rev-parse", "--absolute-git-dir"]) do
      parked = Path.join(String.trim_trailing(dir, "\n"), "foreman-records-#{ws.token}")

      if gate["advanced"] do
        base_files =
          case File.ls(parked) do
            {:ok, names} -> names
            _ -> []
          end

        for path <- paths do
          backup = backup_path(parked, path)
          prefix = Path.basename(backup) <> ".base-"

          for name <- base_files, String.starts_with?(name, prefix) do
            file = Path.join(parked, name)

            with {:ok, bytes, _} <- read_file(file),
                 true <- name == prefix <> hash(bytes),
                 do: File.rm(file)
          end

          with {:ok, {mode, oid}} <- entry(git, merged, path),
               {:ok, bytes} <- git.(["cat-file", "blob", oid]),
               {:ok, ^bytes, ^mode} <- read_file(backup),
               do: File.rm(backup)
        end
      end

      case File.rmdir(parked) do
        :ok ->
          :ok

        {:error, :enoent} ->
          :ok

        _ ->
          {:error,
           "Parked records remain at #{parked}; do not delete them without comparing their contents."}
      end
    end
  end

  defp backup_path(parked, path),
    do: Path.join(parked, hash(path))

  defp hash(bytes), do: Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)

  defp make_dir(path) do
    case File.mkdir(path) do
      :ok ->
        File.chmod(path, 0o700)

      {:error, :eexist} ->
        if match?({:ok, %{type: :directory}}, File.lstat(path)), do: :ok, else: {:error, :eexist}

      error ->
        error
    end
  end

  def read(cwd, path) do
    if safe_parents?(cwd, path), do: read_file(Path.join(cwd, path)), else: :skip
  end

  defp safe_parents?(cwd, path) do
    path
    |> String.split("/")
    |> Enum.drop(-1)
    |> Enum.reduce_while(cwd, fn part, parent ->
      dir = Path.join(parent, part)
      if match?({:ok, %{type: :directory}}, File.lstat(dir)), do: {:cont, dir}, else: {:halt, nil}
    end)
    |> is_binary()
  end

  defp read_file(path) do
    with {:ok, %{type: :regular} = stat} <- File.lstat(path),
         {:ok, bytes} <- File.read(path),
         {:ok, after_read} <- File.lstat(path),
         true <- %{stat | atime: after_read.atime} == after_read do
      mode = if (stat.mode &&& 0o100) == 0, do: "100644", else: "100755"
      {:ok, bytes, mode}
    else
      {:error, reason} when reason not in [:enoent, :enotdir] -> {:error, reason}
      _ -> :skip
    end
  end
end
