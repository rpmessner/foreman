defmodule Foreman.Connect.Transport do
  @moduledoc "Child I/O owned by the calling session."

  @typedoc "A program on PATH or a path, plus arguments; not a shell command."
  @type command :: {String.t(), [String.t()]}
  @type child :: term()

  @doc "Opens a child in `cwd` with a non-nil handle unique to that connection."
  @callback open(command(), cwd :: Path.t()) :: {:ok, child()} | {:error, term()}

  @doc "Writes bytes to the child, without adding framing."
  @callback write(child(), iodata()) :: :ok | {:error, term()}

  @doc "Closes a child; safe to call after it exits."
  @callback close(child()) :: :ok

  # Adapters deliver {child, {:data, binary}} and {child, {:exit_status, status}}
  # (or {:EXIT, child, reason} if linked) to the session that called open/2.
end
