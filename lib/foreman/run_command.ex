defmodule Foreman.RunCommand do
  @moduledoc false

  alias Foreman.{FactorySpec, RunConsole}
  alias Foreman.Agent.Local
  alias Foreman.Connect.Session
  alias Foreman.FactorySpec.Check

  @programs ~w(docket hc git gh timeout)
  @lock_address %{family: :local, path: <<0, "foreman.run">>}

  def main(args, lock_address \\ @lock_address)

  def main([], lock_address) do
    Process.flag(:trap_exit, true)

    case with_lock(&start/0, lock_address) do
      {:error, :already_running} -> refuse("Foreman is already running.")
      {:error, sentence} -> refuse(sentence)
    end
  end

  def main(_, _) do
    IO.puts(:stderr, "Usage: foreman run")
    System.halt(2)
  end

  defp start do
    with {:ok, settings} <- settings(System.user_home!(), System.get_env()),
         {:ok, factory} <- FactorySpec.load(settings.factory),
         :ok <- require_programs() do
      run(settings, factory)
    else
      {:error, problems} when is_list(problems) ->
        Check.print_problems(problems)
        System.halt(1)

      {:error, sentence} ->
        refuse(sentence)
    end
  end

  defp refuse(sentence) do
    IO.puts(:stderr, Check.one_line(sentence))
    System.halt(1)
  end

  def settings(home, env) do
    config = xdg(env["XDG_CONFIG_HOME"], Path.join(home, ".config"))
    state = xdg(env["XDG_STATE_HOME"], Path.join(home, ".local/state"))
    file = Path.join(config, "foreman-run/settings.json")

    defaults = %{
      "factory" => Path.join(home, "dev/utils/skills/factory"),
      "runs" => Path.join(state, "foreman-run/runs")
    }

    with {:ok, overrides} <- read_settings(file) do
      settings = Map.merge(defaults, overrides)

      {:ok,
       %{
         factory: Path.expand(settings["factory"]),
         runs: Path.expand(settings["runs"]),
         agent_args: Map.get(settings, "agent_args", %{}),
         docket_uba_11: Map.get(settings, "docket_uba_11", false)
       }}
    end
  end

  defp xdg(<<"/", _::binary>> = path, _default), do: path
  defp xdg(_, default), do: default

  defp read_settings(file) do
    case File.read(file) do
      {:ok, bytes} ->
        with {:ok, settings} when is_map(settings) <- JSON.decode(bytes),
             true <- Enum.all?(Map.delete(settings, "agent_args"), &valid_setting?/1) do
          case validate_agent_args(Map.get(settings, "agent_args", %{})) do
            :ok -> {:ok, settings}
            {:error, sentence} -> {:error, "#{file}: #{sentence}"}
          end
        else
          _ ->
            {:error,
             "#{file}: use a JSON object with absolute paths for factory and runs and a boolean docket_uba_11."}
        end

      {:error, :enoent} ->
        {:ok, %{}}

      {:error, reason} ->
        {:error, "Could not read #{file}: #{:file.format_error(reason)}."}
    end
  end

  defp valid_setting?({key, <<"/", _::binary>> = path}) when key in ~w(factory runs),
    do: not String.contains?(path, <<0>>)

  defp valid_setting?({"docket_uba_11", enabled}), do: is_boolean(enabled)
  defp valid_setting?(_), do: false

  defp validate_agent_args(args) do
    if is_map(args) and
         Enum.all?(args, fn {program, argv} ->
           program in ~w(claude pi) and is_list(argv) and
             Enum.all?(argv, &(is_binary(&1) and not String.contains?(&1, <<0>>)))
         end) do
      case Enum.find(args, fn {program, argv} -> Enum.any?(argv, &model_arg?(program, &1)) end) do
        nil -> :ok
        {program, _} -> {:error, "agent_args.#{program} cannot set the model; use the factory."}
      end
    else
      {:error, "agent_args must map claude or pi to lists of strings without NUL bytes."}
    end
  end

  defp model_arg?(_, "--model"), do: true
  defp model_arg?(_, <<"--model=", _::binary>>), do: true
  defp model_arg?("pi", "--provider"), do: true
  defp model_arg?("pi", <<"--provider=", _::binary>>), do: true
  defp model_arg?(_, _), do: false

  defp require_programs do
    case Enum.reject(@programs, &System.find_executable/1) do
      [] -> :ok
      missing -> {:error, "Required programs not found on PATH: #{Enum.join(missing, ", ")}."}
    end
  end

  @doc false
  def with_lock(fun, address) do
    with {:ok, lock} <- acquire_lock(address || @lock_address) do
      try do
        fun.()
      after
        :socket.close(lock)
      end
    end
  end

  # The Linux kernel holds this name until the process exits, including after SIGKILL.
  # It is independent of the settings, runs folder, and agent socket namespace.
  defp acquire_lock(address) do
    with {:ok, socket} <- :socket.open(:local, :stream, :default) do
      case :socket.bind(socket, address) do
        :ok ->
          {:ok, socket}

        error ->
          :socket.close(socket)
          error
      end
    end
    |> case do
      {:ok, _socket} = ok -> ok
      {:error, :eaddrinuse} -> {:error, :already_running}
      {:error, reason} -> {:error, "Could not lock foreman: #{inspect(reason)}."}
    end
  end

  defp runner_options(settings) do
    opts = [agent_args: settings.agent_args, docket_uba_11: settings.docket_uba_11]

    case System.get_env("RELEASE_ROOT") do
      nil -> opts
      root -> Keyword.put(opts, :agent_cli, Path.join(root, "bin/foreman"))
    end
  end

  defp run(%{runs: folder} = settings, factory) do
    session = __MODULE__.Session

    children = [
      {Session,
       name: session,
       defer_connection: true,
       runs_folder: folder,
       factory: factory,
       cwd: File.cwd!(),
       runner: runner_options(settings),
       handler: {RunConsole, nil}},
      Supervisor.child_spec({Local, session: session, singleton: true}, restart: :permanent)
    ]

    with :ok <- File.mkdir_p(folder),
         {:ok, supervisor} <-
           Supervisor.start_link(children, strategy: :one_for_all, max_restarts: 0) do
      RunConsole.line("Connecting to docket.")
      Session.connect(session)

      receive do
        {:EXIT, ^supervisor, _reason} ->
          RunConsole.line("Foreman stopped because its local runner exited.")
          System.halt(1)
      end
    else
      {:error, {:shutdown, {:failed_to_start_child, Local, reason}}} ->
        refuse("Could not open the foreman agent socket: #{inspect(reason)}.")

      {:error, reason} ->
        refuse("Could not start foreman with run folder #{folder}: #{inspect(reason)}.")
    end
  end
end
