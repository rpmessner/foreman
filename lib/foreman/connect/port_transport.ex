defmodule Foreman.Connect.PortTransport do
  @moduledoc false
  @behaviour Foreman.Connect.Transport

  @impl true
  def open({program, args}, cwd) do
    cwd = Path.expand(cwd)

    if executable = executable(program, cwd) do
      port =
        Port.open({:spawn_executable, executable}, [
          :binary,
          :use_stdio,
          :exit_status,
          {:cd, cwd},
          {:args, args}
        ])

      {:ok, port}
    else
      {:error, :enoent}
    end
  rescue
    error in ErlangError -> {:error, error.original}
  end

  defp executable(program, cwd) do
    if String.contains?(program, "/"),
      do: Path.expand(program, cwd),
      else: System.find_executable(program)
  end

  @impl true
  def write(child, bytes) do
    if Port.command(child, bytes, [:nosuspend]), do: :ok, else: {:error, :busy}
  rescue
    ArgumentError -> {:error, :closed}
  end

  @impl true
  def close(child) do
    Port.close(child)
    :ok
  rescue
    ArgumentError -> :ok
  end
end
