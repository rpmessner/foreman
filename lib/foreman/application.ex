defmodule Foreman.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children =
      case Application.fetch_env(:foreman, :runner) do
        {:ok, opts} -> [{Foreman.Runner, opts}]
        :error -> []
      end

    with {:ok, _pid} = started <- Supervisor.start_link(children, strategy: :one_for_one) do
      IO.puts("foreman #{Application.spec(:foreman, :vsn)} started")
      started
    end
  end
end
