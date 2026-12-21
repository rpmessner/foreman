defmodule Foreman.Runner.Hold do
  @moduledoc false
  alias Foreman.BuildMachine
  alias Foreman.Runner.{AgentResult, Commands, Drive, Packet, RepoFacts}

  def observe(opts, %{record: %{hold: %{} = hold} = record, return_to: return_to} = ctx) do
    cond do
      record.docket_hold == nil and releasable?(record) and not instruction_pending?(record) ->
        owner_release(ctx, return_to)

      hold["cause"] == "owner" or record.recovery != nil ->
        nil

      true ->
        recovery_result(opts, ctx)
    end
  end

  def observe(_opts, _ctx), do: nil

  defp owner_release(ctx, return_to) do
    target = ctx.record.hold["fact"] |> to_string() |> String.split(", waits on ") |> List.last()

    if Enum.any?(ctx.record.questions, &match?(%{"id" => ^target, "status" => "answered"}, &1)) do
      {:owner_answered,
       %{
         return_to: return_to,
         reason: "Owner answered #{target}",
         evidence: "Docket question #{target} is answered"
       }}
    else
      {:owner_released,
       %{
         return_to: return_to,
         reason: "Docket hold released",
         evidence: "docket hold --list: #{ctx.ticket} has no active hold"
       }}
    end
  end

  defp releasable?(%{hold: %{"cause" => "owner", "fact" => "stop instruction " <> id}} = record),
    do: not Enum.any?(record.instructions, &(&1["id"] == id))

  defp releasable?(record) do
    record.hold["cause"] == "owner" or Enum.any?(record.hold_runner, &recovery_agent?/1)
  end

  defp instruction_pending?(%{
         hold: %{"fact" => "instruction " <> fact},
         instructions: instructions
       }) do
    [id | _] = String.split(fact, " ")
    Enum.any?(instructions, &(&1["id"] == id))
  end

  defp instruction_pending?(_record), do: false

  defp recovery_agent?(entry), do: match?(%{"kind" => "agent", "worker" => "recovery"}, entry)

  defp recovery_result(opts, ctx) do
    worker_ctx = put_in(ctx.record.runner, ctx.record.hold_runner)

    with {:result, result} <- AgentResult.read(opts, worker_ctx, "recovery", &recovery_agent?/1),
         {:ok, %{stdout: stdout}} <-
           Commands.script(
             opts,
             ctx.repo,
             "validate_result.py",
             ["recovery", result.path],
             :read_only
           ),
         {:ok, %{"outcome" => outcome, "reason" => reason, "evidence" => evidence} = row} <-
           JSON.decode(stdout),
         {:ok, ^row} <- JSON.decode(result.text),
         :ok <- Drive.unchanged(result) do
      data = %{return_to: ctx.return_to, reason: reason, evidence: evidence, result: result}

      case outcome do
        "resume" ->
          target = return_to(%{"state" => row["resume_at"]})

          cond do
            target != ctx.return_to ->
              {:notice, "resume must name #{ctx.return_to}, the interrupted state"}

            instruction_pending?(ctx.record) ->
              {:notice, "the owner instruction still has no recorded outcome"}

            true ->
              {:recovery_resume, Map.put(data, :target, target)}
          end

        "owner" ->
          {:recovery_owner, data}

        "abandon" ->
          {:notice, "abandon lacks recorded owner authorization"}

        _ ->
          {:notice, "invalid recovery result"}
      end
    else
      status when status in [:not_started, :waiting] -> nil
      {:failure, _, reason} -> {:notice, reason}
      _ -> {:notice, "invalid or unverified recovery result"}
    end
  end

  def owner(opts, %{data: %{instruction: %{"kind" => "stop", "id" => id}}} = ctx) do
    data = Map.merge(ctx.data, %{cause: "owner", fact: "stop instruction #{id}"})

    # Persist the interrupted state first. If stop is inconclusive, the held
    # build never resubmits it; instruct.py owns lookup and the outcome notes.
    with {:ok, []} <- log(opts, %{ctx | data: data}),
         :ok <- Drive.repo_clear(opts, ctx) do
      timeouts = Map.put_new(Keyword.get(opts, :script_timeouts, %{}), "instruct.py", 180_000)

      done(
        Commands.script(
          Keyword.put(opts, :script_timeouts, timeouts),
          ctx.repo,
          "instruct.py",
          ["stop", ctx.ticket, id],
          {:may_act, "instruction #{id} status and Docket hold for #{ctx.ticket}"}
        )
      )
    end
  end

  def owner(opts, %{data: %{docket_hold: expected}} = ctx) do
    with {:ok, ^expected} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket) do
      data =
        Map.merge(ctx.data, %{
          cause: "owner",
          fact: "owner_hold (docket), waits on #{expected["waits_on"] || "owner"}"
        })

      log(opts, %{ctx | data: data})
    else
      _ -> {:error, :hold_changed}
    end
  end

  def return_to(hold) do
    Enum.find(BuildMachine.__fsm__(:states), &(Atom.to_string(&1) == hold["state"]))
  end

  def run({:log_hold, _}, ctx, opts), do: log(opts, ctx)

  def run({:docket_hold, _}, ctx, opts) do
    %{cause: cause, reason: reason} = ctx.data

    with :ok <- Drive.clear(opts, ctx) do
      done(
        Commands.docket(opts, ctx.repo, [
          "hold",
          ctx.ticket,
          "--reason",
          "#{cause}: #{single_line(reason)}",
          "--json"
        ])
      )
    end
  end

  def run({:start_recovery, _}, ctx, opts) do
    head = ctx.record[:head] || get_in(ctx.record, [:fields, "Base SHA"]) || "unknown"
    hold = Map.take(ctx.data, [:cause, :return_to, :fact, :reason])
    instruction = ctx.data[:instruction]

    evidence = "## Interrupted build\n\n```json\n#{JSON.encode!(hold)}\n```\n"

    evidence =
      evidence <>
        question_evidence(ctx) <>
        instruction_evidence(ctx.ticket, instruction) <> stopped_screen(opts, ctx)

    ctx = Map.put(ctx, :packet_evidence, evidence)
    Drive.start_recovery(opts, ctx, head)
  end

  def run({:docket_release, _}, ctx, opts) do
    with :ok <- Drive.repo_clear(opts, ctx),
         :ok <- Drive.unchanged(ctx.data.result),
         {:ok, %{} = hold} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         true <- hold == ctx.record.docket_hold and runner_hold?(ctx.record.hold, hold) do
      case Commands.docket(opts, ctx.repo, ["release", ctx.ticket, "--json"]) do
        {:ok, ticket} when ticket == ctx.ticket ->
          {:ok, []}

        {:ok, _} ->
          {:error, {:result_unknown, "result unknown: check Docket hold for #{ctx.ticket}"}}

        error ->
          done(error)
      end
    else
      _ -> {:error, :hold_changed}
    end
  end

  def run({:log_recovery, _}, ctx, opts) do
    with {:ok, nil} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket) do
      log_recovery(opts, ctx, "resume", ["--resume-at", Atom.to_string(ctx.data.return_to)])
    else
      _ -> {:error, :hold_changed}
    end
  end

  def run({:wait, _}, ctx, opts) do
    with :ok <- Drive.unchanged(ctx.data.result) do
      log_recovery(opts, ctx, "owner", [])
    end
  end

  def run({:log_end, _}, ctx, opts) do
    with :ok <- Drive.repo_clear(opts, ctx),
         address when is_binary(address) <- Drive.terminal(opts),
         evidence when is_binary(evidence) and evidence != "" <- ctx.data[:evidence] do
      done(
        Commands.script(
          opts,
          ctx.repo,
          "loop_record.py",
          [
            "stage",
            ctx.ticket,
            "--to",
            "end",
            "--reason",
            "owner abandoned",
            "--evidence",
            single_line(evidence),
            "--foreman",
            address
          ],
          {:may_act, "#{Packet.loop(ctx)} end"}
        )
      )
    else
      {:error, _} = error -> error
      _ -> {:error, :missing_abandon_evidence}
    end
  end

  def run({:retire_keep, _}, _ctx, _opts),
    do:
      {:error,
       {:retire_keep_unavailable, "closeout.py requires --step, --question or --waits-on"}}

  defp log_recovery(opts, ctx, outcome, extra) do
    event(opts, ctx, "recovery", [
      "--outcome",
      outcome,
      "--reason",
      single_line(ctx.data.reason),
      "--evidence",
      single_line(ctx.data.evidence) | extra
    ])
  end

  def recovery_clear(opts, ctx) do
    expected = %{"cause" => ctx.data.cause, "reason" => single_line(ctx.data.reason)}

    with :ok <- Drive.repo_clear(opts, ctx),
         {:ok, %{} = hold} <- RepoFacts.ticket_hold(opts, ctx.repo, ctx.ticket),
         true <- runner_hold?(expected, hold) and hold["by"] == Drive.terminal(opts) do
      :ok
    else
      _ -> {:error, :hold_changed}
    end
  end

  defp runner_hold?(record, hold),
    do:
      hold["waits_on"] == "rescope" and
        hold["reason"] == "#{record["cause"]}: #{record["reason"]}"

  def log(opts, ctx) do
    %{cause: cause, return_to: state, fact: fact, reason: reason} = ctx.data

    event(opts, ctx, "hold", [
      "--cause",
      cause,
      "--state",
      Atom.to_string(state),
      "--fact",
      single_line(fact),
      "--reason",
      single_line(reason)
    ])
  end

  defp event(opts, ctx, event, fields) do
    with :ok <- Drive.repo_clear(opts, ctx),
         address when is_binary(address) <- Drive.terminal(opts) do
      done(
        Commands.script(
          opts,
          ctx.repo,
          "loop_record.py",
          ["event", ctx.ticket, event, "--foreman", address | fields],
          {:may_act, "#{Packet.loop(ctx)} #{event}"}
        )
      )
    else
      nil -> {:error, :missing_foreman_address}
      error -> error
    end
  end

  defp question_evidence(%{from: :asked} = ctx) do
    round =
      Enum.find_value(ctx.record[:phase_runner] || [], fn
        %{"kind" => "agent", "worker" => "answerer", "round" => round}
        when is_integer(round) and round > 0 ->
          round

        _ ->
          nil
      end)

    packet =
      if round, do: " See the answerer packet at #{Packet.packet_path(ctx, "answerer", round)}."

    """

    ## Unanswered build question

    The question was not resolved by the runner.#{packet} Check Docket for an owner answer or open ask.
    Do not treat an answerer result as authority to relay an answer. Resume only at `#{ctx.data.return_to}`.
    """
  end

  defp question_evidence(_ctx), do: ""

  defp stopped_screen(opts, ctx) do
    address =
      Enum.find_value(ctx.record[:phase_runner] || [], fn
        %{"kind" => "agent", "terminal" => address} -> address
        _ -> nil
      end) || List.first(String.split(get_in(ctx.record, [:fields, "Terminal"]) || ""))

    with true <-
           is_binary(address) and
             Regex.match?(~r/\A(?:[a-zA-Z0-9_.-]+\/)?t[a-zA-Z0-9]+\z/, address),
         {:ok, %{} = row} <- Commands.screen(opts, ctx.repo, address) do
      "\n## Stopped terminal (untrusted evidence only)\n\n" <> JSON.encode!(row)
    else
      _ -> ""
    end
  end

  defp instruction_evidence(_ticket, nil), do: ""

  defp instruction_evidence(ticket, %{"id" => id} = instruction) do
    """
    ## Owner instruction

    ```json
    #{JSON.encode!(instruction)}
    ```

    Read the exact owner instruction in `docket show #{ticket} --json` for ID `#{id}`.
    Use `instruct.py outcome #{ticket} #{id} <seen|acting|done> --evidence <evidence>`
    in note order as work is witnessed; reconcile an interrupted attempt before acting again.
    """
  end

  defp single_line(text), do: text |> String.replace(~r/[\r\n\x00]+/, " ") |> String.trim()

  defp done({:ok, _}), do: {:ok, []}
  defp done(error), do: Drive.failure(error, error)
end
