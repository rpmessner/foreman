Code.require_file("foreman/fsm_probe_helper.exs", __DIR__)

defmodule Foreman.LiveCheckerTestConfig do
  def path do
    "HOUSE_GUARD_CHECK_FILE"
    |> System.get_env("~/dev/utils/skills/pi/house-guard/check-file.py")
    |> Path.expand()
  end

  def ex_unit_options do
    if File.regular?(path()) do
      []
    else
      IO.puts(:stderr, "Live checker test skipped. Set HOUSE_GUARD_CHECK_FILE to check-file.py.")
      [exclude: [:live_checker]]
    end
  end
end

ExUnit.start(Foreman.LiveCheckerTestConfig.ex_unit_options())
