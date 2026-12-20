defmodule Foreman.FsmExtensionsTest do
  use ExUnit.Case, async: true

  @dynamic """
  initial :held
  state :held
  state :working
  state :reviewing
  event :release
  transition :release, from: :held, to: {:data, :return_to, [:working, :reviewing]}
  ignore :release, from: [:working, :reviewing]
  """

  test "a data destination moves to a declared state and renders the possible moves" do
    with {:ok, machine} <- compile(AllowedDestination, @dynamic) do
      assert machine.step(:held, :release, %{return_to: :reviewing}) == {:reviewing, []}
      assert machine.matrix() =~ "-> working (data: return_to)"
      assert machine.matrix() =~ "-> reviewing (data: return_to)"
      assert machine.to_mermaid() =~ "held --> reviewing: release (data: return_to)"
    else
      error -> flunk(inspect(error))
    end
  end

  test "a data destination outside its list fails without effects" do
    with {:ok, machine} <- compile(RejectedDestination, @dynamic) do
      assert machine.step(:held, :release, %{return_to: :held}) ==
               {:error, {:invalid_destination, :return_to, :held}}

      assert machine.step(:held, :release, nil) ==
               {:error, {:invalid_destination, :return_to, nil}}
    else
      error -> flunk(inspect(error))
    end
  end

  test "a guard list falls through if a guard fails" do
    body = """
    initial :idle
    state :idle
    state :ready
    event :go
    guard :ready?
    guard :confirmed?
    def ready?(data, _), do: data == :ready
    def confirmed?(_, payload), do: payload == :yes
    transition :go, from: :idle, to: :ready, guard: [:ready?, :confirmed?]
    ignore :go, from: :any
    """

    with {:ok, machine} <- compile(GuardList, body) do
      assert machine.step(:idle, {:go, :no}, :ready) == {:idle, []}
      assert machine.step(:idle, {:go, :yes}, :ready) == {:ready, []}
    else
      error -> flunk(inspect(error))
    end
  end

  test "row notes render without changing step behavior" do
    body = """
    initial :idle
    state :idle
    state :ready
    event :go
    transition :go, from: :idle, to: :ready, notes: [via: :select, reenter: true]
    ignore :go, from: :ready
    """

    with {:ok, machine} <- compile(RowNotes, body) do
      assert machine.step(:idle, :go, %{}) == {:ready, []}
      assert machine.matrix() =~ "-> ready (via: select, reenter: true)"
      assert machine.to_mermaid() =~ "idle --> ready: go (via: select, reenter: true)"
    else
      error -> flunk(inspect(error))
    end
  end

  defp compile(name, body) do
    module = Module.concat(__MODULE__, name)
    Code.compile_string("defmodule #{inspect(module)} do\nuse Foreman.Fsm\n#{body}\nend")
    {:ok, module}
  rescue
    error in CompileError -> {:error, error.description}
  end
end
