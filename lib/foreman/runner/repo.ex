defmodule Foreman.Runner.Repo do
  @moduledoc false
  use Supervisor, restart: :temporary

  alias Foreman.Runner
  alias Foreman.Runner.Repo.Reader

  def start_link(args), do: Supervisor.start_link(__MODULE__, args)
  def read(pid), do: GenServer.cast(Runner.child(pid, Reader), :read)
  def snapshot(pid), do: GenServer.call(Runner.child(pid, Reader), :snapshot, :infinity)

  @impl true
  def init({path, opts}) do
    Supervisor.init([DynamicSupervisor, {Reader, {self(), path, opts}}], strategy: :one_for_all)
  end
end

defmodule Foreman.Runner.Repo.Reader do
  @moduledoc false
  use GenServer

  alias Foreman.{RepoMachine, Runner}
  alias Foreman.Runner.{Build, Digest, Records, RepoFacts}

  def start_link(args), do: GenServer.start_link(__MODULE__, args)

  @impl true
  def init({parent, path, opts}) do
    {:ok,
     %{
       parent: parent,
       path: path,
       opts: opts,
       mode: RepoMachine.__fsm__(:initial),
       builds: %{},
       initial?: true
     }}
  end

  @impl true
  def handle_cast(:read, state) do
    supervisor = Runner.child(state.parent, DynamicSupervisor)
    facts = RepoFacts.read(state.opts, state.path)
    {mode, []} = RepoMachine.step(state.mode, :reconcile, facts)

    {queue, observations} =
      if mode == :driving do
        {RepoFacts.queue(state.opts, state.path), RepoFacts.observations(state.opts, state.path)}
      else
        {{[], %{}}, RepoFacts.watch_observations(state.opts, state.path)}
      end

    records =
      state.builds
      |> Map.new(fn {ticket, _} -> {ticket, {:unavailable, :missing_record}} end)
      |> Map.merge(candidates(queue))
      |> Map.merge(Records.read(state.opts, state.path, mode))

    watch_mode = if facts.watch_confirmed?, do: mode, else: :unconfirmed

    tickets =
      case observations do
        {:ok, %{tickets: tickets}} -> tickets
        _ -> nil
      end

    {builds, mode} =
      Enum.reduce(Enum.sort(records), {%{}, mode}, fn {ticket, record}, {builds, mode} ->
        pid = build_pid(state, supervisor, ticket)
        record = attach_observations(record, observations, ticket)
        previous_pid = state.builds[ticket]
        baseline? = state.initial? or (is_pid(previous_pid) and previous_pid != pid)
        Build.watch(pid, watch_mode, baseline?, tickets)
        drive? = mode == :driving and match?({:ok, _}, observations)
        event = Build.observe(pid, record, drive?)
        mode = if drive? and event != nil, do: claim(state, mode, pid, ticket, event), else: mode

        {Map.put(builds, ticket, pid), mode}
      end)

    {:noreply, %{state | builds: builds, mode: mode, initial?: false}}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    builds = Map.new(state.builds, fn {ticket, pid} -> {ticket, Build.snapshot(pid)} end)
    {:reply, %{builds: builds, mode: state.mode}, state}
  end

  defp claim(state, mode, pid, ticket, claim) do
    {event, data} = if is_atom(claim), do: {claim, %{}}, else: claim

    data =
      if event == :go_ready,
        do: RepoFacts.select_data(ticket, RepoFacts.queue(state.opts, state.path)),
        else: data

    held = RepoFacts.held?(state.opts, state.path, ticket)

    hold_event? =
      event in [
        :recovery_resume,
        :recovery_owner,
        :owner_released,
        :owner_answered,
        :owner_hold,
        :abandoned
      ]

    fresh = RepoFacts.read(state.opts, state.path)

    with true <- hold_event? or not held,
         {:driving, [step_build: nil]} <- RepoMachine.step(mode, :claimed_step, fresh) do
      data =
        if event == :go_ready,
          do: Map.put(data, :digest_matches, Digest.matches?(state.opts)),
          else: data

      Build.step(pid, event, Map.put(data, :clear, true))
    else
      _ when event == :retired and not is_map_key(data, :follow_up) -> Build.observe_end(pid)
      _ -> :ok
    end

    {mode, []} = RepoMachine.step(mode, :reconcile, fresh)
    mode
  end

  defp attach_observations({:ok, record}, {:ok, observed}, ticket) do
    docket_ticket = observed.tickets[ticket]
    instructions = get_in(observed, [:instructions, ticket]) || []

    cond do
      record.state == :waiting ->
        {:ok, Map.merge(record, %{ticket: docket_ticket, instructions: instructions})}

      record.state in [:done, :abandoned] ->
        {:ok, record}

      not match?(%{"status" => status} when status in ["open", "in_progress"], docket_ticket) ->
        {:error, "loop.md has an in-flight build but docket has no open or claimed ticket"}

      true ->
        {:ok,
         Map.merge(record, %{
           ticket: docket_ticket,
           docket_hold: RepoFacts.owner_hold(observed.holds[ticket]),
           instructions: instructions,
           questions: observed.questions[ticket] || []
         })}
    end
  end

  defp attach_observations(record, _observations, _ticket), do: record

  defp candidates({ready, _capacity}) do
    Map.new(
      for %{"id" => id, "pickup" => pickup} <- ready,
          Records.ticket?(id),
          pickup in ["granted", "unclaimed"],
          do: {id, {:ok, %{state: :waiting, stage: nil}}}
    )
  end

  defp build_pid(state, supervisor, ticket) do
    pid = state.builds[ticket]

    if pid && Process.alive?(pid) do
      pid
    else
      {:ok, pid} =
        DynamicSupervisor.start_child(supervisor, {Build, {state.path, ticket, state.opts}})

      pid
    end
  end
end
