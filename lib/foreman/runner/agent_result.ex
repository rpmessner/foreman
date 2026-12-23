defmodule Foreman.Runner.AgentResult do
  @moduledoc false
  alias Foreman.Runner.{Commands, Packet}

  def read(opts, ctx, worker, accept) do
    case Enum.find(ctx.record[:runner] || [], accept) do
      %{"round" => round, "terminal" => address} = agent
      when is_integer(round) and round > 0 and is_binary(address) ->
        read_started(opts, ctx, worker, round, agent)

      nil ->
        :not_started

      _ ->
        {:failure, :agent_failed, "invalid #{worker} agent record"}
    end
  end

  defp read_started(opts, ctx, worker, round, %{"terminal" => address} = agent) do
    path = Packet.result(ctx, worker, round, agent["inputs"])

    case Commands.terminal(opts, ctx.repo, address) do
      {:ok, %{"address" => ^address} = terminal} ->
        case {right_round?(worker, ctx.ticket, round, terminal), terminal} do
          {false, _} ->
            {:failure, :agent_failed,
             "#{worker} terminal does not match the recorded ticket and round"}

          {true, %{"state" => "finished"}} ->
            result(path, worker, agent)

          {true, %{"state" => "live", "status" => %{"state" => "done"}, "turn" => turn}}
          when is_integer(turn) and turn > 0 ->
            result(path, worker, agent)

          {true, %{"state" => "live", "status" => %{"state" => state}}}
          when state in ["blocked", "error"] ->
            {:failure, :agent_failed, "#{worker} stopped with status #{state}"}

          _ ->
            timeout(opts, ctx, worker, agent)
        end

      {:failed, %{status: 3}} ->
        {:failure, :agent_failed, "#{worker} terminal not found"}

      _ ->
        timeout(opts, ctx, worker, agent)
    end
  end

  defp right_round?("answerer", ticket, round, terminal) do
    expected = Integer.to_string(round)

    match?(
      %{
        "labels" => %{
          "ticket" => ^ticket,
          "runner.worker" => "answerer",
          "runner.round" => ^expected
        }
      },
      terminal
    )
  end

  defp right_round?(_worker, _ticket, _round, _terminal), do: true

  defp result(path, worker, agent) do
    with {:ok, %{type: :regular, size: size}} when size > 0 and size <= 1_048_576 <-
           File.lstat(path),
         {:ok, text} <- File.read(path),
         true <- String.valid?(text) and String.trim(text) != "" do
      {:result, %{agent: agent, path: path, text: text}}
    else
      _ -> {:failure, :agent_failed, "#{worker} ended without a valid result at #{path}"}
    end
  end

  defp timeout(opts, ctx, worker, agent) do
    now = Keyword.get(opts, :clock, &DateTime.utc_now/0).()

    file =
      Path.join([
        Keyword.fetch!(opts, :skills_checkout),
        "factory",
        "workers",
        worker,
        "worker.md"
      ])

    with {:ok, started, _} <- DateTime.from_iso8601(agent["at"] || ""),
         {:ok, %{"x-house" => %{"timeoutSeconds" => seconds}}}
         when is_integer(seconds) and seconds > 0 <-
           Commands.yaml(opts, ctx.repo, file, "parse_frontmatter") do
      if DateTime.diff(now, started, :second) >= seconds,
        do: {:failure, :timeout, "#{worker} timed out"},
        else: :waiting
    else
      _ -> {:failure, :agent_failed, "missing deadline for #{worker}"}
    end
  end
end
