defmodule Foreman.BuildModelTlcTest do
  use ExUnit.Case

  alias Foreman.{BuildModel, FactorySnapshot}

  test "the generated table satisfies all six rules without deadlock" do
    java = System.fetch_env!("JAVA")
    jar = System.fetch_env!("TLA2TOOLS")
    config = Path.expand("../../model/Runner.cfg", __DIR__)

    {output, status} =
      FactorySnapshot.in_temp_dir(fn dir ->
        File.write!(Path.join(dir, "Runner.tla"), BuildModel.render_pinned!())
        File.cp!(config, Path.join(dir, "Runner.cfg"))

        System.cmd(java, ["-XX:+UseParallelGC", "-XX:ActiveProcessorCount=4", "-cp", jar,
          "tlc2.TLC", "-workers", "1", "-config", "Runner.cfg", "Runner.tla"],
          cd: dir, stderr_to_stdout: true)
      end)

    assert status == 0, output
    assert output =~ "Model checking completed. No error has been found."
  end
end
