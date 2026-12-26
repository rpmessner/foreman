defmodule Foreman.Runner.Integration do
  @moduledoc false
  alias Foreman.Runner.{Commands, Drive}

  @sha ~r/\A[0-9a-f]{40}\z/
  @merge ~r/\Agh pr merge ([1-9][0-9]*) --merge --repo ([\w.-]+\/[\w.-]+) --match-head-commit ([0-9a-f]{40})\z/
  @pull ~r{\Ahttps://github\.com/([\w.-]+/[\w.-]+)/pull/([1-9][0-9]*)\z}
  # The two refusals of skills closeout.py require_gates. Only these lead to a regate.
  @stale_gates ["missing gates; run closeout.py regate ", "gates ran against another base; run "]

  def observe(opts, %{from: :awaiting_approve, record: %{approval: approval, head: head}} = ctx) do
    current = approval["head"]

    cond do
      not sha?(current) or not sha?(head) ->
        nil

      current != head ->
        :head_changed

      approval["approved"] == true and is_binary(approval["approved_at"]) ->
        {:approved, %{url: approval["pull"], current_head: current, approved_head: current}}

      approval["reason"] == "closed" ->
        {:no_row, %{reason: "pull closed before integration"}}

      true ->
        if sent_back?(opts, ctx, approval["pull"], head), do: :sent_back
    end
  end

  def observe(_opts, %{from: :merging, pending: %{merge: :verified} = pending}),
    do: {:merge_verified, pending}

  def observe(_opts, %{from: :merging, pending: %{merge: :failed} = pending}),
    do: {:probe_regate, pending}

  # A resume is not evidence that an uncertain command ran or did not run.
  # Wait for newer stage records; do not retry integration or re-hold on the same ambiguity.
  def observe(_opts, %{
        from: :merging,
        record: %{recovery: %{"resume_at" => "merging", hold: %{"cause" => "result-unknown"}}}
      }),
      do: nil

  def observe(_opts, %{from: :merging, ticket: ticket}),
    do:
      {:result_unknown, %{reason: "result unknown: check the recorded integration for #{ticket}"}}

  def observe(_opts, _ctx), do: nil

  defp sent_back?(opts, ctx, url, head) do
    with {:ok, rows} when is_list(rows) <-
           Commands.docket(opts, ctx.repo, ["pull", "sent-back", url, "--json"]),
         {:ok, published, _} <- DateTime.from_iso8601(ctx.record.stage["at"] || "") do
      Enum.any?(rows, fn
        %{"pull" => ^url, "head" => ^head, "at" => at} when is_binary(at) ->
          case DateTime.from_iso8601(at) do
            {:ok, when_sent, _} -> DateTime.after?(when_sent, published)
            _ -> false
          end

        _ ->
          false
      end)
    else
      _ -> false
    end
  end

  def approved(opts, ctx) do
    with {:ok, %{stdout: stdout}} <- Drive.closeout(opts, ctx, ["approved", ctx.ticket]),
         {:ok, line} <- merge_line(stdout, ctx.data.url, ctx.data.current_head) do
      if ctx.from == :merging do
        merge(opts, ctx, line)
      else
        {:ok, [], %{merge_line: line}}
      end
    else
      {:failed, %{stderr: stderr}} = error when is_binary(stderr) ->
        if String.contains?(stderr, @stale_gates),
          do: {:error, {:approval_gates_stale, String.trim(stderr)}},
          else: Drive.failure(error, error)

      error ->
        Drive.failure(error, error)
    end
  end

  def merge(opts, ctx, line) do
    %{url: url, current_head: head} = ctx.data
    pending = Map.take(ctx.data, [:url, :current_head, :approved_head])

    with :ok <- Drive.clear(opts, ctx),
         {:ok,
          %{"approved" => true, "pull" => ^url, "head" => ^head, "approved_at" => approved_at}}
         when is_binary(approved_at) <- Commands.pull(opts, ctx.repo, url),
         :ok <- Drive.clear(opts, ctx) do
      case Commands.line(opts, ctx.repo, line, {:may_act, url}) do
        {:ok, _} -> {:ok, [], Map.put(pending, :merge, :verified)}
        {:failed, %{status: _}} -> {:ok, [], Map.put(pending, :merge, :failed)}
        error -> Drive.failure(error, error)
      end
    else
      _ -> {:error, :approval_no_longer_matches}
    end
  end

  def probe_regate(opts, ctx) do
    with {:ok, gates} <- Drive.gates(ctx) do
      case Drive.closeout(opts, ctx, ["regate", ctx.ticket | gates]) do
        {:ok, _} ->
          {:ok, Map.put(ctx.data, :regate, "pass")}

        {:failed, %{status: 1, stderr: stderr}} ->
          if String.contains?(stderr, ["log:", "CONFLICT"]),
            do: {:ok, Map.put(ctx.data, :regate, "fail")},
            else: {:error, {:regate_unknown, String.trim(stderr)}}

        error ->
          Drive.failure(error, error)
      end
    end
  end

  defp merge_line(stdout, url, head) do
    with [_, repo, number] <- Regex.run(@pull, url || ""),
         [line] <-
           stdout |> String.split("\n") |> Enum.filter(&String.starts_with?(&1, "gh pr merge ")),
         [_, ^number, ^repo, ^head] <- Regex.run(@merge, line) do
      {:ok, line}
    else
      _ -> {:error, :no_exact_pinned_merge_line}
    end
  end

  defp sha?(head), do: is_binary(head) and Regex.match?(@sha, head)
end
