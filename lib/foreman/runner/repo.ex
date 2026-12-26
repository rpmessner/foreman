defmodule Foreman.Runner.Repo do
  @moduledoc false
  use Supervisor, restart: :temporary

  alias Foreman.Runner
  alias Foreman.Runner.Repo.Reader

  def start_link(args), do: Supervisor.start_link(__MODULE__, args)
  def read(pid, question \\ nil), do: GenServer.cast(Runner.child(pid, Reader), {:read, question})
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
  alias Foreman.Runner.{Build, Digest, Lines, Records, RepoFacts}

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
       notes_refusal: nil,
       settings_refusal: nil,
       initial?: true
     }}
  end

  @impl true
  def handle_cast({:read, question}, state) do
    supervisor = Runner.child(state.parent, DynamicSupervisor)
    facts = RepoFacts.read(state.opts, state.path)
    {mode, []} = RepoMachine.step(state.mode, :reconcile, facts)
    refusal = facts[:notes_refusal]

    if refusal != nil and refusal != state.notes_refusal do
      Lines.output(
        state.opts,
        "foreman: #{Path.basename(state.path)} is set to drive but is not driving: " <>
          "#{refusal} (.factory/imports/house.yaml)"
      )
    end

    state = %{state | notes_refusal: refusal}

    {queue, observations} =
      if mode == :driving do
        {RepoFacts.queue(state.opts, state.path), RepoFacts.observations(state.opts, state.path)}
      else
        {{[], %{}}, RepoFacts.watch_observations(state.opts, state.path)}
      end

    # Said once per change, and only while a build waits to start.
    state =
      if mode == :driving and candidates(queue) != %{} do
        refusal = RepoFacts.settings_refusal(state.opts, state.path)

        if refusal != nil and refusal != state.settings_refusal do
          Lines.output(
            state.opts,
            "foreman: leaves new builds in #{Path.basename(state.path)} to its coordinator: " <>
              "#{refusal} (docket settings show)"
          )
        end

        %{state | settings_refusal: refusal}
      else
        state
      end

    tickets =
      case observations do
        {:ok, %{tickets: tickets}} -> tickets
        _ -> nil
      end

    records =
      state.builds
      |> Map.new(fn {ticket, _} -> {ticket, {:unavailable, :missing_record}} end)
      |> Map.merge(candidates(queue))
      |> Map.merge(Records.read(state.opts, state.path, mode, tickets || %{}))

    case question do
      {ticket, _} when not is_map_key(records, ticket) ->
        ignore_question(state, ticket, "build record disappeared")

      _ ->
        :ok
    end

    watch_mode = if facts.watch_confirmed?, do: mode, else: :unconfirmed

    {builds, mode} =
      Enum.reduce(Enum.sort(records), {%{}, mode}, fn {ticket, record}, {builds, mode} ->
        pid = build_pid(state, supervisor, ticket)
        record = attach_observations(record, observations, ticket)
        previous_pid = state.builds[ticket]
        baseline? = state.initial? or (is_pid(previous_pid) and previous_pid != pid)
        Build.watch(pid, watch_mode, baseline?, tickets)
        drive? = mode == :driving and match?({:ok, _}, observations)

        text =
          case question do
            {^ticket, text} when drive? ->
              text

            {^ticket, _} ->
              ignore_question(state, ticket, question_refusal(facts, mode))
              nil

            _ ->
              nil
          end

        mode =
          case Build.observe(pid, record, drive?, text) do
            {:ignored_question, reason} ->
              ignore_question(state, ticket, reason)
              mode

            event when drive? and event != nil ->
              claim(state, mode, pid, ticket, event)

            _ ->
              mode
          end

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
        :owner_resume,
        :link_recovery,
        :owner_hold,
        :abandoned,
        :finish_abandon_retirement
      ]

    fresh = RepoFacts.read(state.opts, state.path)

    # A build the runner already drives finishes under the rules it started with.
    startable =
      event != :go_ready or RepoFacts.settings_refusal(state.opts, state.path) == nil

    with true <- startable,
         true <- hold_event? or not held,
         {:driving, [step_build: nil]} <- RepoMachine.step(mode, :claimed_step, fresh) do
      data =
        if event == :go_ready,
          do: Map.put(data, :digest_matches, Digest.matches?(state.opts)),
          else: data

      case Build.step(pid, event, Map.put(data, :clear, true)) do
        {:error, :records_changed} when event == :question ->
          ignore_question(state, ticket, "build records changed before the claim")

        _ ->
          :ok
      end
    else
      _ when event == :question and held ->
        ignore_question(state, ticket, "ticket is held or its hold could not be checked")

      _ when event == :question ->
        {fresh_mode, []} = RepoMachine.step(mode, :reconcile, fresh)
        ignore_question(state, ticket, question_refusal(fresh, fresh_mode))

      _ when event == :retired and not is_map_key(data, :follow_up) ->
        Build.observe_end(pid)

      _ ->
        :ok
    end

    {mode, []} = RepoMachine.step(mode, :reconcile, fresh)
    mode
  end

  defp ignore_question(state, ticket, reason),
    do: Lines.question_ignored(state.opts, state.path, ticket, reason)

  defp question_refusal(%{parked: true}, _mode), do: "repo is parked"
  defp question_refusal(_facts, :paused), do: "repo is paused"

  defp question_refusal(%{coordinator: true, watch_confirmed?: true}, _mode),
    do: "repo has a live coordinator"

  defp question_refusal(_facts, :watching), do: "repo is watching"
  defp question_refusal(_facts, :driving), do: "repo observations are unavailable"

  defp attach_observations({:ok, record}, {:ok, observed}, ticket) do
    docket_ticket = observed.tickets[ticket]
    instructions = get_in(observed, [:instructions, ticket]) || []

    closed_research_review? =
      record.state == :reviewing and match?(%{"status" => "closed"}, docket_ticket) and
        RepoFacts.research_ticket?(ticket, docket_ticket)

    cond do
      record.state == :waiting ->
        {:ok, Map.merge(record, %{ticket: docket_ticket, instructions: instructions})}

      record.state in [:done, :abandoned] ->
        {:ok, record}

      not closed_research_review? and
          not match?(%{"status" => status} when status in ["open", "in_progress"], docket_ticket) ->
        {:error, "loop.md has an in-flight build but docket has no open or claimed ticket"}

      true ->
        {:ok,
         Map.merge(record, %{
           ticket: docket_ticket,
           docket_hold: RepoFacts.owner_hold(observed.holds[ticket]),
           instructions: instructions,
           owner_abandonment: get_in(observed, [:abandons, ticket]),
           questions: observed.questions[ticket] || []
         })}
    end
  end

  defp attach_observations(record, _observations, _ticket), do: record

  defp candidates({ready, _capacity}) do
    Map.new(
      for %{"id" => id, "pickup" => pickup} = row <- ready,
          Records.ticket?(id),
          pickup in ["granted", "unclaimed"] or RepoFacts.design_can_start?(row),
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
