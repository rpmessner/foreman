defmodule Foreman.Runner do
  @moduledoc "Supervises the registry poller and one supervisor per tracked repo."
  use Supervisor

  alias Foreman.Runner.{Digest, Poller, Repo}

  def start_link(opts), do: Supervisor.start_link(__MODULE__, opts)

  @impl true
  def init(opts) do
    Supervisor.init(
      [DynamicSupervisor, {Poller, {self(), Digest.install(opts)}}],
      strategy: :one_for_all
    )
  end

  @doc "Queue a read with an optional build question; other messages only wake."
  def wake(runner, line) when is_binary(line), do: send(child(runner, Poller), {:line, line})

  @doc "Trigger the same read as a scheduled poll, without changing the timer."
  def poll(runner), do: send(child(runner, Poller), :wake)

  @doc "Read the current in-memory view, after any reads already queued by the poller."
  def snapshot(runner) do
    runner
    |> child(Poller)
    |> GenServer.call(:repos, :infinity)
    |> Map.new(fn {path, pid} -> {path, Repo.snapshot(pid)} end)
  end

  @doc false
  def child(supervisor, id) do
    {^id, pid, _, _} = List.keyfind(Supervisor.which_children(supervisor), id, 0)
    pid
  end
end

defmodule Foreman.Runner.Poller do
  @moduledoc false
  use GenServer
  alias Foreman.Runner
  alias Foreman.Runner.{Commands, Digest, Lines, Question, Repo}

  def start_link(args), do: GenServer.start_link(__MODULE__, args)

  @impl true
  def init({parent, opts}) do
    {:ok, %{parent: parent, opts: opts, repos: %{}, input: nil}, {:continue, :start}}
  end

  @impl true
  def handle_continue(:start, state) do
    input = start_input(state.opts)
    handle_info(:tick, %{state | input: input})
  end

  @impl true
  def handle_call(:repos, _from, state), do: {:reply, state.repos, state}
  def handle_call({:line, line}, _from, state), do: {:reply, :ok, read(state, line)}

  @impl true
  def handle_info(:tick, state) do
    state = read(state)

    case Keyword.get(state.opts, :poll, 60_000) do
      :manual -> :ok
      interval -> Process.send_after(self(), :tick, interval)
    end

    {:noreply, state}
  end

  def handle_info(:wake, state), do: {:noreply, read(state)}
  def handle_info({:line, line}, state), do: {:noreply, read(state, line)}
  def handle_info({ref, _}, %{input: %Task{ref: ref}} = state), do: {:noreply, state}

  def handle_info({:DOWN, ref, :process, _, _}, %{input: %Task{ref: ref}} = state),
    do: {:noreply, %{state | input: nil}}

  defp start_input(opts) do
    if input = Keyword.get(opts, :input) do
      poller = self()

      Task.async(fn ->
        Enum.each(IO.stream(input, :line), fn line ->
          GenServer.call(poller, {:line, line}, :infinity)
        end)
      end)
    end
  end

  defp read(state, line \\ nil) do
    Digest.matches?(state.opts)

    case Commands.repos(state.opts) do
      {:ok, paths} ->
        question = route_question(state.opts, paths, line)
        supervisor = Runner.child(state.parent, DynamicSupervisor)

        Enum.each(Map.drop(state.repos, paths), fn {_path, pid} ->
          DynamicSupervisor.terminate_child(supervisor, pid)
        end)

        repos =
          Map.new(paths, fn path ->
            pid = repo_pid(supervisor, path, state)

            case question do
              {:question, ^path, ticket, text} -> Repo.read(pid, {ticket, text})
              _ -> Repo.read(pid)
            end

            {path, pid}
          end)

        %{state | repos: repos}

      {:error, _reason} ->
        route_question(state.opts, :unavailable, line)
        state
    end
  end

  defp route_question(opts, paths, line) do
    case Question.route(paths, line) do
      {:ignored, ticket, reason} -> Lines.question_ignored(opts, nil, ticket, reason)
      result -> result
    end
  end

  defp repo_pid(supervisor, path, state) do
    pid = state.repos[path]

    if is_pid(pid) and Process.alive?(pid) do
      pid
    else
      {:ok, pid} = DynamicSupervisor.start_child(supervisor, {Repo, {path, state.opts}})
      pid
    end
  end
end
