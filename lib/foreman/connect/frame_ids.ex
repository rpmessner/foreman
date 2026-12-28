defmodule Foreman.Connect.FrameIds do
  @moduledoc false

  # An ACK erases the outbox entry. Keep the high-water mark separately so
  # neither an ACK nor a session restart lets Foreman reuse an issued ID.
  def next(folder) do
    path = Path.join(folder, ".frame-id")
    temporary = path <> ".tmp"

    with {:ok, previous} <- read(path),
         :ok <- discard(temporary),
         id = previous + 1,
         :ok <- save(temporary, path, id) do
      {:ok, "foreman-#{id}"}
    end
  end

  defp read(path) do
    case File.read(path) do
      {:ok, bytes} ->
        case Integer.parse(bytes) do
          {n, "\n"} when n >= 0 -> {:ok, n}
          _ -> {:error, :invalid_frame_id_file}
        end

      {:error, :enoent} ->
        {:ok, 0}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp save(temporary, path, id) do
    saved =
      with {:ok, :ok} <-
             File.open(temporary, [:write, :exclusive, :binary, :raw], fn file ->
               with :ok <- File.chmod(temporary, 0o600),
                    :ok <- :file.write(file, "#{id}\n"),
                    do: :file.sync(file)
             end),
           :ok <- File.rename(temporary, path) do
        :ok
      else
        {:ok, {:error, _} = error} -> error
        {:error, _} = error -> error
      end

    if saved != :ok, do: discard(temporary)
    saved
  end

  defp discard(path) do
    case File.rm(path) do
      {:error, :enoent} -> :ok
      result -> result
    end
  end
end
