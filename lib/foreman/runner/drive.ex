defmodule Foreman.Runner.Drive do
  @moduledoc false
  @behaviour Foreman.Runner.Effects

  alias Foreman.{BuildGuards, RepoMachine}

  alias Foreman.Runner.{
    AgentResult,
    Commands,
    Effects,
    Hold,
    Integration,
    Packet,
    Question,
    RepoFacts
  }

  def observe(_opts, %{
        from: :briefing,
        record: %{fields: %{"Check launch" => "usage limit on " <> _ = reason}}
      }),
      do: {:usage_limit, %{reason: reason}}

  def observe(_opts, %{from: :briefing, record: %{fields: %{"Launch" => _}}}) do
    {:launch_failed,
     %{
       reason:
         "launch was attempted without a confirmed build stage; inspect the recorded terminal"
     }}
  end

  def observe(opts, %{from: :briefing} = ctx) do
    case agent_result(opts, ctx, "briefer") do
      {:result, result} -> {:brief_written, %{result: result}}
      {:failure, event, reason} -> {event, %{reason: reason}}
      _ -> nil
    end
  end

  def observe(_opts, %{from: :launching, record: %{state: :building} = record}),
    do: {:started, visibility(record[:ticket])}

  def observe(opts, %{from: from, record: record} = ctx) when from in [:building, :correcting] do
    terminal = get_in(record, [:fields, "Terminal"]) || ""

    case String.split(terminal) do
      [address | _] -> builder_status(opts, ctx, address)
      [] -> nil
    end
  end

  def observe(opts, %{from: :asked} = ctx) do
    active = put_in(ctx.record.runner, ctx.record.phase_runner)

    case agent_result(opts, active, "answerer") do
      {:result, _result} -> {:no_row, %{reason: Question.unavailable()}}
      {:failure, event, reason} -> {event, %{reason: reason}}
      _ -> nil
    end
  end

  def observe(opts, %{from: :reviewing} = ctx) do
    review = put_in(ctx.record.runner, ctx.record.phase_runner)

    case agent_result(opts, review, "reviewer") do
      {:result, result} -> verdict(opts, ctx, result)
      {:failure, event, reason} -> {event, %{reason: reason}}
      _ -> nil
    end
  end

  def observe(opts, %{from: :writing_pr} = ctx) do
    case writer_result(opts, ctx, "publish") do
      {:result, result} ->
        cond do
          recorded?(ctx, "writer", result, "pr-written") ->
            {:result_unknown, %{reason: "result unknown: check publication for #{ctx.ticket}"}}

          ctx.record.stage["to"] == "build" and not may_still_skip_review?(opts, ctx) ->
            {:no_row,
             %{reason: "review routing or visibility no longer allows publishing without review"}}

          true ->
            {:pr_written, %{result: result}}
        end

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      _ ->
        nil
    end
  end

  def observe(_opts, %{from: :publishing, record: %{state: :awaiting_approve, approval: approval}}),
      do: {:published, %{url: approval["pull"]}}

  def observe(_opts, %{from: :publishing, pending: %{publish: event}})
      when event in [:gate_failed, :conflict], do: {event, %{}}

  def observe(opts, %{from: :closing} = ctx) do
    case agent_result(opts, ctx, "follow-up") do
      {:result, result} ->
        if ctx.record[:stage]["to"] == "end", do: {:retired, %{follow_up: result}}

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        case writer_result(opts, ctx, "close-out") do
          {:result, result} -> {:evidence_written, %{result: result}}
          {:failure, event, reason} -> {event, %{reason: reason}}
          _ -> nil
        end

      :waiting ->
        nil
    end
  end

  def observe(opts, ctx), do: Integration.observe(opts, ctx)

  defp builder_status(opts, ctx, address) do
    current = Keyword.get(opts, :clock, &DateTime.utc_now/0).()
    seconds = Keyword.get(opts, :builder_timeout, 28_800)
    started = DateTime.from_iso8601(ctx.record.stage["at"] || "")

    case Commands.terminal(opts, ctx.repo, address) do
      {:ok, %{"address" => ^address, "state" => "finished"}} ->
        {:agent_failed, %{reason: "builder ended without a report"}}

      {:ok, %{"address" => ^address, "status" => %{"state" => "done"}, "turn" => turn}}
      when is_integer(turn) and turn > 0 ->
        {:agent_failed, %{reason: "builder finished its turn without a report"}}

      _ ->
        with {:ok, at, _} <- started, true <- DateTime.diff(current, at, :second) >= seconds do
          {:timeout, %{reason: "builder report timed out"}}
        else
          _ -> nil
        end
    end
  end

  def invalid_result(opts, ctx, result) do
    case record_result(opts, ctx, result.agent["worker"], result, "invalid") do
      {:ok, _} -> :ok
      error -> failure(error, error)
    end
  end

  def complete_follow_up(opts, ctx) do
    with :ok <- unchanged(ctx.data.follow_up),
         {:ok, _} <- record_result(opts, ctx, "follow-up", ctx.data.follow_up, "complete") do
      :ok
    else
      error -> failure(error, error)
    end
  end

  defp writer_result(opts, ctx, job) do
    AgentResult.read(opts, ctx, "writer", fn row ->
      match?(%{"kind" => "agent", "worker" => "writer", "inputs" => [_ | _]}, row) and
        hd(row["inputs"]) == job
    end)
  end

  defp verdict(opts, ctx, result) do
    terminal = result.agent["terminal"]
    round = result.agent["round"]
    base = get_in(ctx.record, [:fields, "Base SHA"])

    with {:ok, %{stdout: stdout}} <-
           Commands.script(
             opts,
             ctx.repo,
             "validate_result.py",
             ["verdict", result.path],
             :read_only
           ),
         {:ok,
          %{
            "ticket" => ticket,
            "round" => ^round,
            "base" => ^base,
            "head" => reviewed,
            "verdict" => verdict,
            "reviewer" => reviewer
          }}
         when ticket == ctx.ticket <- JSON.decode(stdout),
         true <-
           reviewer == %{
             "worker" => "reviewer",
             "terminal" => terminal,
             "harness" => result.agent["harness"],
             "model" => result.agent["model"]
           },
         {:ok, head} <- head(opts, ctx) do
      data = Map.merge(visibility(ctx.record[:ticket]), %{result: result, head: head})

      if reviewed == head and reviewed == result.agent["head"] do
        case verdict do
          "pass" -> {:verdict_pass, data}
          "findings" -> {:verdict_findings, data}
          "sent-back" -> {:verdict_sent_back, data}
        end
      else
        if stale_results(ctx) < 1 or recorded?(ctx, "reviewer", result, "stale") do
          {:retry_review, data}
        else
          {:agent_failed, %{reason: "second stale reviewer verdict", result: result}}
        end
      end
    else
      :timeout ->
        {:timeout, %{reason: "review verdict validation timed out"}}

      _ ->
        {:agent_failed,
         %{reason: "invalid review verdict or unverified branch head", result: result}}
    end
  end

  defp stale_results(ctx) do
    ctx.record[:runner]
    |> Enum.take_while(fn entry ->
      not match?(
        %{"kind" => "result", "worker" => "reviewer", "outcome" => outcome}
        when outcome != "stale",
        entry
      )
    end)
    |> Enum.count(
      &match?(%{"kind" => "result", "worker" => "reviewer", "outcome" => "stale"}, &1)
    )
  end

  def reported(opts, repo, ticket) do
    needs_review = RepoFacts.needs_review(opts, repo)

    # Unlike `docket ls`, `show` includes the parsed visibility of the ticket.
    visual =
      with false <- needs_review,
           {:ok, %{"id" => ^ticket} = shown} <-
             Commands.docket(opts, repo, ["show", ticket, "--json"]) do
        visibility(shown)
      else
        _ -> %{}
      end

    {:reported, Map.put(visual, :needs_review, needs_review)}
  end

  defp may_still_skip_review?(opts, ctx) do
    {:reported, data} = reported(opts, ctx.repo, ctx.ticket)
    BuildGuards.check(:review_not_required_and_non_visible, data, nil)
  end

  defp visibility(%{"visual" => "no"}), do: %{visible: false}
  defp visibility(%{"visual" => "specified"}), do: %{visible: true, specified: true}
  defp visibility(%{"visual" => "yes"}), do: %{visible: true}
  defp visibility(_), do: %{}

  defp agent_result(opts, ctx, worker),
    do:
      AgentResult.read(opts, ctx, worker, &match?(%{"kind" => "agent", "worker" => ^worker}, &1))

  def terminal(opts),
    do: Keyword.get_lazy(opts, :terminal, fn -> System.get_env("HC_TERMINAL_ID") end)

  def build_slug(title) do
    words = title |> String.downcase() |> String.split(~r/[^a-z0-9]+/, trim: true)

    case Enum.take(words, 3) do
      [] -> "build"
      words -> Enum.join(words, "-")
    end
  end

  @impl true
  def run({:launch_prepare, _}, %{from: :waiting} = ctx, opts) do
    title = get_in(ctx.record, [:ticket, "title"]) || ""
    name = "#{ctx.ticket}-#{build_slug(title)}"

    kind =
      case get_in(ctx.record, [:ticket, "type"]) do
        "bug" -> "fix"
        "chore" -> "chore"
        _ -> "feat"
      end

    launch(opts, ctx, ["prepare", ctx.ticket, "--name", name, "--branch", "#{kind}/#{ctx.ticket}"])
    |> done()
  end

  def run({:start_briefer, _}, ctx, opts) do
    with {:ok, fields} <- Packet.fields(ctx) do
      template =
        Path.join(Keyword.fetch!(opts, :dispatch), "../brief-template.md") |> Path.expand()

      brief = Path.join(Packet.dir(ctx), Path.basename(fields["Brief"] || "brief.md"))

      ticket =
        case Commands.docket(opts, ctx.repo, ["show", ctx.ticket, "--json"]) do
          {:ok, %{"id" => id} = row} when id == ctx.ticket ->
            "## Ticket record\n\n```json\n#{JSON.encode!(row)}\n```\nRead the approved spec named in the ticket before filling."

          _ ->
            "Read docket show #{ctx.ticket} and the approved spec it names before filling."
        end

      start_worker(
        opts,
        Map.put(ctx, :packet_evidence, ticket),
        "briefer",
        1,
        fields["Base SHA"],
        [Packet.loop(ctx), brief, template]
      )
    end
  end

  def run({:launch_fill, _}, %{from: :briefing, data: %{result: result}} = ctx, opts) do
    with :ok <- unchanged(result),
         {:ok, fields} <- Packet.fields(ctx),
         :ok <- adopt_prepared(opts, ctx, fields),
         {:ok, _} <- record_result(opts, ctx, "briefer", result, "written") do
      if already_filled?(ctx, fields) do
        {:ok, []}
      else
        case launch(opts, ctx, ["fill", ctx.ticket, "--from", result.path]) do
          {:failed, %{status: 2, stderr: err}} -> {:error, {:agent_failed, String.trim(err)}}
          reply -> done(reply)
        end
      end
    else
      error -> failure(error, error)
    end
  end

  def run({:launch_start, _}, %{from: :briefing} = ctx, opts) do
    case launch(opts, ctx, ["start", ctx.ticket]) do
      {:failed, %{status: status, stderr: "launch: usage limit on " <> _ = err}}
      when status in [1, 2] ->
        {:error, {:usage_limit, String.trim(err)}}

      {:failed, %{status: status, stderr: err}} when status in [1, 2] ->
        {:error, {:launch_failed, String.trim(err)}}

      reply ->
        done(reply)
    end
  end

  def run({:start_answerer, _}, ctx, opts) do
    with {:ok, question, inputs} <- Question.packet(opts, ctx) do
      quoted = question |> String.split("\n") |> Enum.map_join("\n", &("> " <> &1))
      ctx = Map.put(ctx, :packet_evidence, "## Build question (evidence)\n\n#{quoted}")

      start_worker(
        opts,
        ctx,
        "answerer",
        next_round(ctx, "answerer"),
        ctx.record.fields["Base SHA"],
        inputs
      )
    end
  end

  def run({:relay_answer, _}, _ctx, _opts),
    do: {:error, {:answerer_unavailable, Question.unavailable()}}

  def run({:log_review, _}, ctx, opts),
    do: launch(opts, ctx, ["review-start", ctx.ticket]) |> done()

  def run({name, _}, ctx, opts) when name in [:start_reviewer, :start_reviewer_with_log],
    do: start_reviewer(opts, ctx)

  def run({:log_publish, _}, %{from: :reviewing} = ctx, opts) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "reviewer", result, "pass") do
      stage(opts, ctx, "publish", "review passed; writing the PR", "head #{current}", [
        "--head",
        current,
        "--review-result",
        "pass",
        "--review-evidence",
        result.path
      ])
      |> done()
    else
      error -> failure(error, error)
    end
  end

  def run({:start_pr_writer, _}, %{from: :building} = ctx, opts) do
    with {:ok, head} <- head(opts, ctx) do
      start_publish_writer(opts, ctx, head, [])
    end
  end

  def run({:start_pr_writer, _}, ctx, opts),
    do: start_publish_writer(opts, ctx, ctx.data.head, [ctx.data.result.path])

  def run({:publish_with_brief_gates, _}, ctx, opts) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, title, body} <- pr_text(result.text),
         {:ok, gates} <- gates(ctx),
         :ok <- verify_writer_head(opts, ctx, result),
         :ok <- clear(opts, ctx),
         :ok <- write_pr(ctx, body),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "pr-written") do
      case closeout(opts, ctx, ["publish", ctx.ticket, "--title", title | gates]) do
        {:ok, _} ->
          {:ok, []}

        {:failed, %{stderr: "failed at gates " <> _}} ->
          {:ok, [], %{publish: :gate_failed}}

        {:failed, %{stderr: "failed at merge " <> _}} ->
          {:ok, [], %{publish: :conflict}}

        {:failed, %{status: status}} ->
          {:error,
           {:result_unknown,
            "result unknown: check publication for #{ctx.ticket} (exit #{status})"}}

        other ->
          done(other)
      end
    else
      error -> failure(error, error)
    end
  end

  def run({:print_pr_line, _}, ctx, _opts), do: {:ok, [{:pr, ctx.data.url}]}
  def run({:approved, _}, ctx, opts), do: Integration.approved(opts, ctx)

  def run({:run_guarded_merge, _}, ctx, opts),
    do: Integration.merge(opts, ctx, ctx.data.merge_line)

  def run({:sync_main, _}, ctx, opts), do: script(opts, ctx, "sync-main.py", ["."]) |> done()

  def run({:install, _}, ctx, opts) do
    case closeout(opts, ctx, ["install", ctx.ticket]) do
      {:ok, _} ->
        inputs = ["close-out", Packet.loop(ctx), Path.join(Packet.dir(ctx), "install.json")]

        start_worker(
          opts,
          ctx,
          "writer",
          next_round(ctx, "writer"),
          ctx.data.current_head,
          inputs
        )

      {:failed, %{stderr: stderr}} ->
        {:error, {:install_failed, String.trim(stderr)}}

      error ->
        done(error)
    end
  end

  def run({:retire_close, _}, ctx, opts) do
    result = ctx.data.result
    evidence = String.trim(result.text)

    with true <- byte_size(evidence) <= 8192 and not String.contains?(evidence, <<0>>),
         :ok <- unchanged(result),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "evidence-written") do
      if ctx.record.stage["to"] == "end" do
        {:ok, []}
      else
        with {:ok, %{stdout: stdout}} <-
               closeout(opts, ctx, ["retire", ctx.ticket, "--close", evidence]) do
          epics =
            Regex.scan(~r/^finished_epic ([\w.-]+): /m, stdout, capture: :all_but_first)
            |> List.flatten()

          {:ok, [], %{finished_epics: epics}}
        else
          error -> done(error)
        end
      end
    else
      false -> {:error, {:agent_failed, "invalid close-out evidence"}}
      error -> failure(error, error)
    end
  end

  def run({:start_follow_up, _}, ctx, opts) do
    report = Path.basename(get_in(ctx.record, [:fields, "Report"]) || "report.md")
    inputs = [Packet.loop(ctx), Path.join(Packet.dir(ctx), report), ctx.data.result.path]

    start_worker(
      opts,
      ctx,
      "follow-up",
      next_round(ctx, "follow-up"),
      ctx.data.result.agent["head"],
      inputs
    )
  end

  def run({:publish_records_pr, _}, ctx, opts) do
    Enum.reduce_while(ctx.data[:finished_epics] || [], {:ok, []}, fn epic, {:ok, _} ->
      case closeout(opts, ctx, [
             "records",
             "--ticket",
             epic,
             "--title",
             "Record close-out for #{epic}"
           ]) do
        {:ok, _} -> {:cont, {:ok, []}}
        error -> {:halt, done(error)}
      end
    end)
  end

  def run({:launch_fix_round_with_stuck_review_model_policy, _}, ctx, opts),
    do: fix_round(opts, ctx, "findings", [])

  def run({:launch_sent_back_round, _}, ctx, opts),
    do: fix_round(opts, ctx, "sent-back", ["--sent-back"])

  def run({name, _} = effect, ctx, opts)
      when name in [
             :log_hold,
             :docket_hold,
             :start_recovery,
             :docket_release,
             :log_recovery,
             :wait,
             :log_end,
             :retire_keep
           ],
      do: Hold.run(effect, ctx, opts)

  def run(effect, ctx, _opts), do: Effects.Unavailable.run(effect, ctx, nil)

  def retry_review(opts, ctx) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, _} <- record_result(opts, ctx, "reviewer", result, "stale") do
      start_reviewer(opts, ctx)
    else
      error -> failure(error, error)
    end
  end

  defp start_publish_writer(opts, ctx, head, review_inputs) do
    dir = Packet.dir(ctx)
    report = Path.basename(get_in(ctx.record, [:fields, "Report"]) || "report.md")

    inputs =
      ["publish", Packet.loop(ctx)] ++
        review_inputs ++ [Path.join(dir, report), Path.join(dir, "gates.json")]

    start_worker(opts, ctx, "writer", next_round(ctx, "writer"), head, inputs)
  end

  defp start_reviewer(opts, ctx) do
    with {:ok, head} <- head(opts, ctx),
         {:ok, fields} <- Packet.fields(ctx),
         base when is_binary(base) <- fields["Base SHA"],
         true <- sha?(base),
         {:ok, %{stdout: diff}} <-
           Commands.argv(
             opts,
             ctx.repo,
             ["git", "diff", "--no-ext-diff", "--no-textconv", "#{base}...#{head}", "--"],
             :read_only
           ) do
      round = next_round(ctx, "reviewer")
      dir = Packet.dir(ctx)
      brief = Path.join(dir, Path.basename(fields["Brief"] || "brief.md"))
      report = Path.join(dir, Path.basename(fields["Report"] || "report.md"))
      gates = Path.join(dir, "gates.json")
      logs = Path.wildcard(Path.join(dir, "gate-fail-*.log"))

      ctx =
        Map.put(
          ctx,
          :packet_evidence,
          "Base: #{base}\n\n## Diff against base\n\n````\n#{diff}\n````"
        )

      start_worker(opts, ctx, "reviewer", round, head, [
        Packet.loop(ctx),
        brief,
        report,
        gates | logs
      ])
    else
      error -> failure(error, {:invalid_review_inputs, error})
    end
  end

  defp fix_round(opts, ctx, outcome, flags) do
    result = ctx.data.result

    path =
      Path.join(Packet.dir(ctx), "evidence/runner-reviewer-#{result.agent["round"]}-round.md")

    text =
      "## This round\nRead the #{outcome} verdict at #{result.path} and address its findings or sent-back reasons.\n"

    with :ok <- unchanged(result),
         {:ok, _} <- record_result(opts, ctx, "reviewer", result, outcome),
         :ok <- File.write(path, text, [:exclusive]) do
      launch(opts, ctx, ["round", ctx.ticket, "--from", path | flags]) |> done()
    else
      error -> failure(error, error)
    end
  end

  defp stage(opts, ctx, to, reason, evidence, args) do
    case terminal(opts) do
      address when is_binary(address) ->
        script(opts, ctx, "loop_record.py", [
          "stage",
          ctx.ticket,
          "--to",
          to,
          "--reason",
          reason,
          "--evidence",
          evidence,
          "--foreman",
          address | args
        ])

      _ ->
        {:error, :missing_foreman_address}
    end
  end

  def closeout(opts, ctx, args) do
    # Dispatch permits up to 30 minutes for each gate plus checkout/publish work.
    per_gate = Enum.count(args, &(&1 == "--gate"))
    deadline = max(per_gate, 1) * 1_800_000 + 120_000
    timeouts = Map.put_new(Keyword.get(opts, :script_timeouts, %{}), "closeout.py", deadline)
    script(Keyword.put(opts, :script_timeouts, timeouts), ctx, "closeout.py", args)
  end

  defp pr_text(text) do
    case String.split(text, "\n\n", parts: 2) do
      ["Title: " <> title, "## Summary\n" <> _ = body] ->
        if String.trim(title) != "" and not String.contains?(title, ["\r", "\n", <<0>>]),
          do: {:ok, title, body},
          else: {:error, {:agent_failed, "invalid PR title"}}

      _ ->
        {:error, {:agent_failed, "PR result needs Title and body"}}
    end
  end

  defp verify_writer_head(opts, ctx, result) do
    expected = result.agent["head"]

    case head(opts, ctx) do
      {:ok, ^expected} -> :ok
      _ -> {:error, {:agent_failed, "branch changed since the PR writer started"}}
    end
  end

  defp write_pr(ctx, body) do
    path = Path.join(Packet.dir(ctx), "pr.md")

    case File.lstat(path) do
      {:error, :enoent} -> File.write(path, body, [:exclusive])
      {:ok, %{type: :regular, links: 1}} -> File.write(path, body)
      _ -> {:error, :unsafe_pr_path}
    end
  end

  def gates(ctx) do
    with {:ok, %{"Brief" => brief}} <- Packet.fields(ctx),
         path = Path.join(Packet.dir(ctx), Path.basename(brief)),
         {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, text} <- File.read(path),
         [_, done] <- Regex.run(~r/^## Done when[^\n]*\n((?:(?!^## ).*\n?)*)/m, text),
         [_ | _] = matches <-
           Regex.scan(~r/^(?:- )?Gate(?:, from the worktree root)?: `([^`\n]+)`\s*$/m, done) do
      {:ok, Enum.flat_map(matches, fn [_, gate] -> ["--gate", gate] end)}
    else
      _ -> {:error, :missing_brief_gates}
    end
  end

  defp head(opts, ctx) do
    with {:ok, fields} <- Packet.fields(ctx),
         branch when is_binary(branch) <- fields["Branch"],
         {:ok, %{stdout: stdout}} <-
           Commands.argv(
             opts,
             ctx.repo,
             ["git", "rev-parse", "--verify", "refs/heads/#{branch}"],
             :read_only
           ),
         head = String.trim(stdout),
         true <- sha?(head) do
      {:ok, head}
    else
      _ -> {:error, :branch_head_unavailable}
    end
  end

  defp sha?(value), do: is_binary(value) and Regex.match?(~r/\A[0-9a-f]{40}\z/, value)

  defp next_round(ctx, worker) do
    (ctx.record[:runner] || [])
    |> Enum.find_value(0, fn
      %{"kind" => "agent", "worker" => ^worker, "round" => round} when is_integer(round) -> round
      _ -> nil
    end)
    |> Kernel.+(1)
  end

  defp already_filled?(ctx, fields) do
    with brief when is_binary(brief) <- fields["Brief"],
         path = Path.join(Packet.dir(ctx), Path.basename(brief)),
         {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, text} <- File.read(path) do
      not String.contains?(text, "<<FILL:")
    else
      _ -> false
    end
  end

  defp adopt_prepared(opts, ctx, fields) do
    address = terminal(opts)
    old = fields["Switch coordinator"] || fields["Coordinator"]

    cond do
      not is_binary(address) or not is_binary(old) ->
        {:error, :missing_foreman_address}

      old == address ->
        :ok

      true ->
        case Commands.terminal(opts, ctx.repo, old) do
          {:ok, %{"state" => "finished"}} -> switch_foreman(opts, ctx, address)
          {:failed, %{status: 3}} -> switch_foreman(opts, ctx, address)
          _ -> {:error, :previous_foreman_not_proven_gone}
        end
    end
  end

  defp switch_foreman(opts, ctx, address) do
    case script(opts, ctx, "loop_record.py", ["update", ctx.ticket, "--coordinator", address]) do
      {:ok, _} -> :ok
      other -> other
    end
  end

  def unchanged(result) do
    with {:ok, %{type: :regular}} <- File.lstat(result.path),
         {:ok, bytes} when bytes == result.text <- File.read(result.path) do
      :ok
    else
      _ -> {:error, {:agent_failed, "result changed at #{result.path}"}}
    end
  end

  defp record_result(opts, ctx, worker, result, outcome) do
    fields = %{"worker" => worker, "path" => result.path, "outcome" => outcome}

    recorded =
      if recorded?(ctx, worker, result, outcome) do
        {:ok, :already_recorded}
      else
        runner(opts, ctx, "result", fields)
      end

    with {:ok, _} <- recorded do
      _ = Packet.discard(ctx, worker, result.agent["round"])
      recorded
    end
  end

  defp recorded?(ctx, worker, result, outcome) do
    Enum.any?(
      ctx.record[:runner] || [],
      &match?(
        %{"kind" => "result", "worker" => ^worker, "path" => path, "outcome" => ^outcome}
        when path == result.path,
        &1
      )
    )
  end

  def start_recovery(opts, ctx, head) do
    ctx = Map.put(ctx, :recovery_worker?, true)
    start_worker(opts, ctx, "recovery", next_round(ctx, "recovery"), head, [Packet.loop(ctx)])
  end

  defp start_worker(opts, ctx, worker, round, head, inputs) when is_binary(head) do
    with :ok <- worker_clear(opts, ctx, worker),
         {:ok, packet} <- Packet.write(ctx, worker, round, head, inputs),
         {:ok, %{stdout: stdout}} <-
           launch(opts, ctx, [
             "worker",
             worker,
             ctx.ticket,
             "--round",
             Integer.to_string(round),
             "--packet",
             packet
           ]),
         {:ok,
          %{
            "address" => address,
            "worker" => ^worker,
            "round" => ^round,
            "harness" => harness,
            "model" => model,
            "timeout_seconds" => timeout
          }} <- JSON.decode(stdout),
         true <-
           is_binary(address) and is_binary(harness) and is_binary(model) and is_integer(timeout) and
             timeout > 0,
         {:ok, _} <-
           runner(opts, ctx, "agent", %{
             "worker" => worker,
             "harness" => harness,
             "model" => model,
             "terminal" => address,
             "round" => round,
             "head" => head,
             "inputs" => inputs
           }) do
      {:ok, [{:agent, worker, address}]}
    else
      error ->
        failure(error, {:result_unknown, "result unknown: check #{worker} for #{ctx.ticket}"})
    end
  end

  defp start_worker(_opts, _ctx, worker, _round, _head, _inputs),
    do: {:error, {:invalid_head, worker}}

  defp runner(opts, ctx, kind, fields),
    do: script(opts, ctx, "loop_record.py", ["runner", ctx.ticket, kind, JSON.encode!(fields)])

  defp launch(opts, ctx, args) do
    timeouts = Map.put_new(Keyword.get(opts, :script_timeouts, %{}), "launch.py", 180_000)
    script(Keyword.put(opts, :script_timeouts, timeouts), ctx, "launch.py", args)
  end

  defp worker_clear(opts, %{recovery_worker?: true} = ctx, "recovery"),
    do: Hold.recovery_clear(opts, ctx)

  defp worker_clear(opts, ctx, _worker), do: clear(opts, ctx)

  defp script(opts, ctx, file, args) do
    guard =
      case {ctx[:recovery_worker?], file} do
        {true, "launch.py"} -> &Hold.recovery_clear/2
        {true, "loop_record.py"} -> &repo_clear/2
        _ -> &clear/2
      end

    with :ok <- guard.(opts, ctx) do
      Commands.script(
        opts,
        ctx.repo,
        file,
        args,
        {:may_act, "#{ctx.ticket} #{file} #{hd(args)} and #{Packet.loop(ctx)}"}
      )
    end
  end

  def clear(opts, ctx) do
    if RepoFacts.held?(opts, ctx.repo, ctx.ticket),
      do: {:error, :repo_no_longer_clear},
      else: repo_clear(opts, ctx)
  end

  def repo_clear(opts, ctx) do
    case RepoMachine.step(:driving, :claimed_step, RepoFacts.read(opts, ctx.repo)) do
      {:driving, [step_build: nil]} -> :ok
      _ -> {:error, :repo_no_longer_clear}
    end
  end

  defp done({:ok, _}), do: {:ok, []}
  defp done(error), do: failure(error, error)

  def failure({:result_unknown, _} = error, _default), do: {:error, error}
  def failure(:timeout, _default), do: {:error, :timeout}
  def failure({:error, _} = error, _default), do: error
  def failure(_error, default), do: {:error, default}
end
