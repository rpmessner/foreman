defmodule Foreman.RunnerCommandsTest do
  use ExUnit.Case, async: true

  alias Foreman.Connect.RunnerCommands.System, as: Commands

  @tag :tmp_dir
  test "a timed-out command cannot leave its shell or its child running", %{tmp_dir: dir} do
    assert {:error, :timeout, output} =
             Commands.run([timeout: 200], "sh", ["-c", "sleep 2 & echo $$ $!; wait"], dir)

    assert [shell, child] = String.split(output)
    for pid <- [shell, child], do: assert_ended(pid, 100)
  end

  defp assert_ended(pid, attempts) do
    case File.read("/proc/#{pid}/stat") do
      {:error, reason} when reason in [:enoent, :esrch] ->
        :ok

      {:ok, info} ->
        unless info =~ ~r/\) Z / do
          assert attempts > 0, "process #{pid} is still running after timeout"

          receive do
          after
            5 -> assert_ended(pid, attempts - 1)
          end
        end
    end
  end
end
