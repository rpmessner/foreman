defmodule Foreman.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    with {:ok, _pid} = started <- Supervisor.start_link([], strategy: :one_for_one) do
      IO.puts("foreman #{Application.spec(:foreman, :vsn)} started")
      started
    end
  end
end
