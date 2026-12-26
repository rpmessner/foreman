defmodule Foreman.BuildModelCheck do
  @moduledoc false

  alias Foreman.FactorySnapshot

  @external_resource Path.expand("../../model/Runner.cfg", __DIR__)
  @config File.read!(@external_resource)
  @tlc_tool "http:tla2tools[url=https://github.com/tlaplus/tlaplus/releases/download/v1.7.4/tla2tools.jar,checksum=sha256:936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88]@1.7.4"
  @java_tool "java@temurin-25"
  @setup "Install TLC 1.7.4 and Java 11+ with mise before running the check, " <>
           "or set TLA2TOOLS to tla2tools.jar and JAVA to a Java 11+ executable."

  def check(model, env \\ System.get_env(), config \\ @config) do
    with {:ok, jar, java} <- toolchain(env) do
      FactorySnapshot.in_temp_dir(fn dir ->
        File.write!(Path.join(dir, "Runner.tla"), model)
        File.write!(Path.join(dir, "Runner.cfg"), config)

        args = [
          "-Djava.io.tmpdir=#{dir}",
          "-XX:+UseParallelGC",
          "-XX:ActiveProcessorCount=4",
          "-Xmx512m",
          # Next is one disjunct per table row, which TLC walks recursively: the default
          # thread stack overflows at about 120 rows.
          "-Xss16m",
          "-cp",
          jar,
          "tlc2.TLC",
          "-workers",
          "1",
          "-config",
          "Runner.cfg",
          "Runner.tla"
        ]

        case System.cmd(java, args, cd: dir, stderr_to_stdout: true) do
          {out, 0} ->
            if out =~ "Model checking completed. No error has been found." and
                 out =~ ~r/^\d+ states generated, \d+ distinct states found, 0 states left/m,
               do: {:ok, out},
               else: {:error, "TLC exited without a complete check:\n#{out}"}

          {out, status} ->
            {:error, "TLC failed (exit #{status}):\n#{out}"}
        end
      end)
    end
  end

  defp toolchain(env) do
    jar_override = env["TLA2TOOLS"]
    jar = jar_override || mise(["where", @tlc_tool], env, &Path.join(&1, "tla2tools.jar"))

    if jar && File.regular?(jar) do
      java =
        env["JAVA"] ||
          if(jar_override,
            do: "java",
            else: mise(["which", "java", "--tool", @java_tool], env, & &1)
          )

      case java && System.find_executable(java) do
        nil -> {:error, "Cannot find Java (#{inspect(java)}). #{@setup}"}
        java -> {:ok, Path.expand(jar), Path.expand(java)}
      end
    else
      {:error, "Cannot find TLC (#{inspect(jar)}). #{@setup}"}
    end
  end

  defp mise(args, env, on_found) do
    with checkout when is_binary(checkout) <- env["FOREMAN_SKILLS_CHECKOUT"],
         true <- File.dir?(checkout),
         mise when is_binary(mise) <- System.find_executable("mise"),
         {path, 0} <-
           System.cmd(mise, args,
             cd: checkout,
             env: [{"MISE_OFFLINE", "1"}],
             stderr_to_stdout: true
           ),
         path when path != "" <- String.trim(path) do
      on_found.(path)
    else
      _ -> nil
    end
  end
end
