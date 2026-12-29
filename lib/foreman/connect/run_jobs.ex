defmodule Foreman.Connect.RunJobs do
  @moduledoc false

  alias Foreman.{Connect, Runs}
  alias Foreman.Connect.{Runner, Session}
  require Logger

  def recover(%{runner: nil} = state), do: state

  def recover(state) do
    Enum.reduce(state.conversation.runs, state, fn {run, _}, state -> reconcile(state, run) end)
  end

  def committed(%{runner: nil} = state, _writes, _effects), do: state

  def committed(state, writes, effects) do
    state =
      Enum.reduce(effects, state, fn
        {:start, offer}, state ->
          job(state, offer["run"], {:prepare, offer}, fn ->
            Runner.prepare(state.runner, state.factory, offer)
          end)

        _, state ->
          state
      end)

    Enum.reduce(writes, state, fn
      {:persist, %{"status" => status, "run" => run}}, state
      when status in ~w(stopping finished) ->
        reconcile(state, run)

      _, state ->
        state
    end)
  end

  def permit_terminal(state, run, pid) do
    with {^pid, _, :launch} <- state.jobs[run],
         %{"status" => "offered", "launch" => launch} = record <- record(state, run) do
      intent = Map.put(launch, "terminal_requested", true)

      case save(state, run, %{record | "launch" => intent}) do
        {:ok, state} -> {:reply, :ok, state}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    else
      _ -> {:reply, {:error, :not_offered}, state}
    end
  end

  def result(state, run, pid, result) do
    case state.jobs[run] do
      {^pid, ref, kind} ->
        Process.demonitor(ref, [:flush])
        settle(drop(state, run), run, kind, result)

      _ ->
        state
    end
  end

  def down(state, ref, reason) do
    case Enum.find(state.jobs, fn {_, job} -> match?({_, ^ref, _}, job) end) do
      {run, {_, _, kind}} ->
        settle(drop(state, run), run, kind, {:error, "Workspace job exited: #{inspect(reason)}"})

      nil ->
        state
    end
  end

  def retry(state, run, summary) do
    case state.jobs[run] do
      :retry -> reconcile(drop(state, run), run, summary)
      _ -> state
    end
  end

  defp settle(state, run, {:prepare, offer}, {:ok, launch, invocation}) do
    case record(state, run) do
      %{"status" => "offered"} = record ->
        case save(state, run, Map.put(record, "launch", launch)) do
          {:ok, state} ->
            session = self()

            job(state, run, :launch, fn ->
              Runner.launch(state.runner, launch, offer, invocation, fn ->
                GenServer.call(session, {:permit_terminal, run}, :infinity)
              end)
            end)

          {:error, reason} ->
            reconcile(state, run, "Could not save the launch intent: #{inspect(reason)}.")
        end

      _ ->
        reconcile(state, run)
    end
  end

  defp settle(state, run, :launch, {:ok, workspace, stage}) do
    case record(state, run) do
      %{"status" => "offered"} ->
        frame = %{
          "type" => "progress",
          "run" => run,
          "stage" => stage,
          "note" => "Agent started."
        }

        case Session.workspace_request(state, frame, %{started_workspace: workspace}) do
          {state, :ok} -> state
          {state, {:error, _}} -> reconcile(state, run, "Could not record the started agent.")
        end

      _ ->
        reconcile(state, run)
    end
  end

  defp settle(state, run, {:cleanup, summary}, :ok), do: complete(state, run, summary)

  defp settle(state, run, {:cleanup, summary}, {:error, reason}),
    do: retry_later(state, run, summary, reason)

  defp settle(state, run, :launch, {:error, reason, :no_terminal}),
    do: reconcile(state, run, {reason, false})

  defp settle(state, run, _job, {:error, reason}), do: reconcile(state, run, reason)

  defp reconcile(state, run, summary \\ "Foreman could not complete the interrupted start.") do
    if Map.has_key?(state.jobs, run) do
      state
    else
      record = record(state, run)

      case record && Connect.workspace_recovery(record) do
        action when action in [:interrupt_start, :end_workspace] ->
          case record do
            %{"workspace" => %{"terminals" => [_ | _] = terminals}} ->
              job(state, run, {:cleanup, summary}, fn ->
                Runner.end_terminals(state.runner, terminals, state.cwd)
              end)

            %{"launch" => launch} ->
              job(state, run, {:cleanup, summary}, fn ->
                terminal? =
                  launch["terminal_requested"] == true and not match?({_, false}, summary)

                Runner.rollback(state.runner, launch, terminal?)
              end)

            %{"status" => "finished"} ->
              state

            _ ->
              complete(state, run, summary)
          end

        _ ->
          state
      end
    end
  end

  defp complete(state, run, summary) do
    case record(state, run) do
      %{"status" => "finished"} = record ->
        case save(state, run, Connect.clear_terminals(record)) do
          {:ok, state} -> state
          {:error, reason} -> retry_later(state, run, summary, reason)
        end

      %{"status" => status} = record when status in ~w(offered stopping) ->
        {outcome, message} =
          cond do
            Connect.claim_refused?(record) ->
              {"failed", "Docket refused the first progress frame."}

            status == "offered" ->
              {"failed", if(is_tuple(summary), do: elem(summary, 0), else: summary)}

            true ->
              {"stopped", "Run stopped."}
          end

        frame = %{"type" => "finish", "run" => run, "outcome" => outcome, "summary" => message}

        case Session.workspace_request(state, frame, %{workspace_ended?: true}) do
          {state, :ok} ->
            state

          {state, {:error, reason}} ->
            if record(state, run)["status"] == "finished",
              do: state,
              else: retry_later(state, run, summary, reason)
        end
    end
  end

  defp job(state, run, kind, work) do
    session = self()
    key = {state.folder, run}

    # An old job may still be in an OS call after the session dies. Drain it
    # before a replacement session rolls back the saved intent. A job that
    # has not acquired the lock yet must not start work for a dead session.
    {pid, ref} =
      spawn_monitor(fn ->
        result =
          :global.trans(
            {key, self()},
            fn ->
              if Process.alive?(session), do: work.(), else: {:error, "Session ended."}
            end,
            [node()]
          )

        send(session, {:run_job, run, self(), result})
      end)

    put_in(state.jobs[run], {pid, ref, kind})
  end

  defp retry_later(state, run, summary, reason) do
    Logger.warning(
      "Foreman could not clean up run #{inspect(run)}: #{inspect(reason)}; will retry"
    )

    Process.send_after(self(), {:retry_workspace, run, summary}, state.retry_interval)
    put_in(state.jobs[run], :retry)
  end

  defp drop(state, run), do: update_in(state.jobs, &Map.delete(&1, run))
  defp record(state, run), do: state.conversation.runs[run]

  defp save(state, run, record) do
    with :ok <- Runs.put(state.folder, record) do
      {:ok, put_in(state.conversation.runs[run], record)}
    end
  end
end
