defmodule Foreman.Agent.Local do
  @moduledoc "Same-user Unix socket for agent commands; started alongside an existing session."
  use GenServer, restart: :transient

  alias Foreman.Agent.{BranchFacts, Commands}

  @socket_opts [
    :local,
    :binary,
    active: false,
    packet: 4,
    packet_size: 1_048_576,
    send_timeout: 2_000
  ]
  @filename ~r/\Aagent-(?:run|[0-9a-f]{16})\.sock\z/
  @unavailable "Foreman is not running."
  @no_reply "Foreman did not confirm the request."

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @doc "`FOREMAN_AGENT_NAMESPACE` can isolate a separate instance for a release check."
  def namespace, do: System.get_env("FOREMAN_AGENT_NAMESPACE")

  def call(namespace, terminal, action) do
    with {:ok, directory} <- private_directory(namespace, false),
         {:ok, names} <- File.ls(directory) do
      names
      |> Enum.filter(&Regex.match?(@filename, &1))
      |> Enum.flat_map(fn name ->
        case :gen_tcp.connect(address(directory, name), 0, @socket_opts, 500) do
          {:ok, socket} -> [socket]
          {:error, _} -> []
        end
      end)
      |> exchange(JSON.encode!([terminal, action]))
    else
      _ -> {:error, @unavailable}
    end
  end

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)
    session = Keyword.fetch!(opts, :session)
    facts = Keyword.get(opts, :branch_facts, BranchFacts.GitHub)

    with {:ok, directory} <- private_directory(Keyword.get(opts, :namespace, namespace()), true),
         {:ok, name} <- socket_name(directory, opts[:singleton]),
         {:ok, listener} <-
           :gen_tcp.listen(0, [{:ifaddr, address(directory, name)} | @socket_opts]) do
      monitor = Process.monitor(session)
      {:ok, acceptor} = Task.start_link(fn -> accept(listener, session, facts) end)
      {:ok, {listener, Path.join(directory, name), monitor, acceptor}}
    else
      {:error, reason} -> {:stop, reason}
    end
  end

  @impl true
  def handle_info({:DOWN, monitor, :process, _, _}, {_, _, monitor, _} = state),
    do: {:stop, :normal, state}

  def handle_info({:EXIT, acceptor, reason}, {_, _, _, acceptor} = state),
    do: {:stop, reason, state}

  def handle_info(_, state), do: {:noreply, state}

  @impl true
  def terminate(_, {listener, path, _, _}) do
    :gen_tcp.close(listener)
    File.rm(path)
    :ok
  end

  # `foreman run` holds the machine lock before binding this path, so any
  # file left here by a process that did not shut down is stale.
  defp socket_name(directory, true) do
    name = "agent-run.sock"

    case File.rm(Path.join(directory, name)) do
      :ok -> {:ok, name}
      {:error, :enoent} -> {:ok, name}
      {:error, _} = error -> error
    end
  end

  defp socket_name(_directory, _),
    do: {:ok, "agent-#{Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)}.sock"}

  defp private_directory(namespace, create?) do
    with {:ok, suffix} <- directory_suffix(namespace),
         {output, 0} <- System.cmd("id", ["-u"]),
         {uid, ""} <- output |> String.trim() |> Integer.parse() do
      directory = "/tmp/foreman-agent-#{uid}#{suffix}"
      if create?, do: System.cmd("mkdir", ["-m", "700", "--", directory], stderr_to_stdout: true)

      case File.lstat(directory) do
        {:ok, %{type: :directory, uid: ^uid, mode: mode}}
        when Bitwise.band(mode, 0o777) == 0o700 ->
          {:ok, directory}

        _ ->
          {:error, :no_private_socket_directory}
      end
    else
      _ -> {:error, :no_private_socket_directory}
    end
  end

  defp directory_suffix(nil), do: {:ok, ""}

  defp directory_suffix(namespace) when is_binary(namespace) do
    if Regex.match?(~r/\A[a-zA-Z0-9_-]{1,24}\z/, namespace),
      do: {:ok, "-" <> namespace},
      else: :error
  end

  defp address(directory, name), do: {:local, Path.join(directory, name)}

  defp accept(listener, session, facts) do
    case :gen_tcp.accept(listener) do
      {:ok, socket} ->
        {:ok, _} = Task.start(fn -> reply(socket, session, facts) end)
        accept(listener, session, facts)

      {:error, :closed} ->
        :ok

      {:error, reason} ->
        exit(reason)
    end
  end

  defp reply(socket, session, facts) do
    with {:ok, packet} <- :gen_tcp.recv(socket, 0, 2_000),
         {:ok, [terminal, action]} <- JSON.decode(packet) do
      {status, sentence} = Commands.run(session, terminal, action, facts)
      :gen_tcp.send(socket, JSON.encode!([Atom.to_string(status), sentence]))
    end
  catch
    :exit, _ -> :gen_tcp.send(socket, JSON.encode!(["error", @no_reply]))
  after
    :gen_tcp.close(socket)
  end

  defp exchange([socket], request) when byte_size(request) <= 1_048_576 do
    with :ok <- :gen_tcp.send(socket, request),
         {:ok, packet} <- :gen_tcp.recv(socket, 0, 60_000),
         {:ok, [status, sentence]} when is_binary(sentence) <- JSON.decode(packet) do
      case status do
        "ok" -> {:ok, sentence}
        "error" -> {:error, sentence}
        _ -> {:error, @no_reply}
      end
    else
      _ -> {:error, @no_reply}
    end
  after
    :gen_tcp.close(socket)
  end

  defp exchange(sockets, _) do
    Enum.each(sockets, &:gen_tcp.close/1)

    case sockets do
      [] -> {:error, @unavailable}
      [_] -> {:error, "The request is too large."}
      _ -> {:error, "More than one foreman is running."}
    end
  end
end
