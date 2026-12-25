defmodule Foreman.Runner.Drive do
  @moduledoc false
  @behaviour Foreman.Runner.Effects

  alias Foreman.{BuildGuards, RepoMachine}

  alias Foreman.Runner.{
    AgentResult,
    Commands,
    Design,
    Effects,
    Hold,
    Integration,
    Packet,
    Question,
    Records,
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
    case Records.research_send_back(ctx.record.stage) do
      nil ->
        observe_brief(agent_result(opts, ctx, "briefer"))

      review ->
        current = put_in(ctx.record.runner, ctx.record.phase_runner)
        attempt = Records.research_attempt(ctx, review)

        case agent_result(opts, current, "briefer") do
          :not_started ->
            if Enum.any?(ctx.record.runner, &(Map.delete(&1, "at") == attempt)),
              do: research_prepare_unknown(ctx)

          result ->
            observe_brief(result)
        end
    end
  end

  def observe(opts, %{from: :launching, record: %{state: state}} = ctx)
      when state in [:building, :designing] do
    case Design.initial(opts, ctx) do
      {:ok, line, facts, _shown} ->
        recorded = get_in(ctx.record, [:fields, "Design"])
        expected_stage = if line == Design.mockups(), do: :designing, else: :building

        if state == expected_stage and (is_nil(line) or line == recorded),
          do: {:started, facts},
          else:
            {:launch_failed, %{reason: "launch stage disagrees with the docket design decision"}}

      {:error, reason} ->
        {:launch_failed, %{reason: reason}}
    end
  end

  def observe(opts, %{from: :designing} = ctx), do: observe_mockups(opts, ctx)

  def observe(opts, %{from: :design_pick} = ctx) do
    if revision_attempted?(ctx) do
      {:result_unknown, %{reason: "check the interrupted design revision launch"}}
    else
      with "/" <> _ = tree <- get_in(ctx.record, [:fields, "Worktree"]),
           {:error, :enoent} <- File.lstat(tree) do
        case Design.decision(opts, ctx) do
          {:picked, line} -> {:picked, %{design: line}}
          :revise -> {:revise, %{}}
          _ -> nil
        end
      else
        _ -> nil
      end
    end
  end

  def observe(opts, %{from: :rebriefing} = ctx) do
    case job_result(opts, ctx, "briefer", "picked build", :phase_runner) do
      {:result, result} ->
        if recorded?(ctx, "briefer", result, "written"),
          do: {:result_unknown, %{reason: "check the interrupted picked-design launch"}},
          else: {:brief_written, %{result: result}}

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        phase_timeout(opts, ctx, "missing picked-build briefer receipt")

      :waiting ->
        nil
    end
  end

  def observe(opts, %{from: :relaunching, record: %{state: :building}} = ctx) do
    with {:ok, line, %{picked: true}, _shown} <- Design.initial(opts, ctx),
         ^line <- get_in(ctx.record, [:fields, "Design"]) do
      {:started, %{}}
    else
      _ -> {:launch_failed, %{reason: "real launch does not record the current owner pick"}}
    end
  end

  def observe(opts, %{from: :relaunching} = ctx),
    do: phase_timeout(opts, ctx, "no confirmed build stage after picked-design launch")

  def observe(opts, %{from: :design_review} = ctx) do
    case job_result(opts, ctx, "reviewer", "mockups", :phase_runner) do
      {:result, result} ->
        cond do
          recorded?(ctx, "reviewer", result, "findings") ->
            {:result_unknown, %{reason: "check whether the mockup findings round launched"}}

          recorded?(ctx, "reviewer", result, "pass") ->
            {:result_unknown, %{reason: "check whether the design question writer launched"}}

          true ->
            verdict(opts, ctx, result)
        end

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        phase_timeout(opts, ctx, "missing mockup reviewer receipt")

      :waiting ->
        nil
    end
  end

  def observe(opts, %{from: :writing_design_question} = ctx) do
    case job_result(opts, ctx, "writer", "design question", :phase_runner) do
      {:result, result} -> {:design_question_written, %{result: result}}
      {:failure, event, reason} -> {event, %{reason: reason}}
      :not_started -> {:result_unknown, %{reason: "missing design question writer receipt"}}
      :waiting -> nil
    end
  end

  def observe(opts, %{from: :filing_design_question} = ctx) do
    with %{"round" => round, "inputs" => inputs} = agent <- Design.writer(ctx.record.phase_runner),
         path = Packet.result(ctx, "writer", round, inputs),
         {:open, id} <- Design.draft_status(ctx.record.phase_runner, path),
         true <- Design.confirmed_question?(opts, ctx, id) do
      {:design_question_open, %{design_question: id, result: %{path: path, agent: agent}}}
    else
      _ -> {:result_unknown, %{reason: "check the recorded design question filing or retirement"}}
    end
  end

  def observe(opts, %{from: from, record: record} = ctx) when from in [:building, :correcting] do
    terminal = get_in(record, [:fields, "Terminal"]) || ""

    case String.split(terminal) do
      [address | _] -> builder_status(opts, ctx, address)
      [] -> nil
    end
  end

  def observe(opts, %{from: :asked} = ctx), do: Question.observe(opts, ctx)

  def observe(opts, %{from: :reviewing} = ctx) do
    cond do
      Records.research_attempted?(ctx.record.phase_runner) ->
        research_prepare_unknown(ctx)

      RepoFacts.research_ticket?(ctx.ticket, ctx.record[:ticket]) ->
        case ctx.record.ticket["status"] do
          "closed" ->
            with {:ok, data} <-
                   RepoFacts.research_accept(opts, ctx.repo, ctx.ticket, ctx.record.questions) do
              {:research_accepted, data}
            else
              _ -> nil
            end

          _ ->
            with {:ok, data} <- research_revision(opts, ctx, ctx.record.questions) do
              {:research_sent_back, data}
            else
              _ -> nil
            end
        end

      Records.research_closeout(ctx.record.stage) ->
        nil

      true ->
        review = put_in(ctx.record.runner, ctx.record.phase_runner)

        case agent_result(opts, review, "reviewer") do
          {:result, result} -> verdict(opts, ctx, result)
          {:failure, event, reason} -> {event, %{reason: reason}}
          _ -> nil
        end
    end
  end

  def observe(opts, %{from: :trying} = ctx) do
    case job_result(opts, ctx, "presenter", "try-it", :phase_runner) do
      {:result, result} ->
        if Enum.any?(["presented", "try-failed"], &recorded?(ctx, "presenter", result, &1)),
          do:
            {:result_unknown,
             %{reason: "check the recorded try-it outcome before retrying its effect"}},
          else: try_result(opts, ctx, result)

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        phase_timeout(opts, ctx, "missing try-it presenter receipt")

      :waiting ->
        nil
    end
  end

  def observe(opts, %{from: :writing_pr, record: %{stage: %{"from" => "try-it"}}} = ctx) do
    case try_head(opts, ctx) do
      {:ok, _} -> observe_pr_writer(opts, ctx)
      :stale -> {:routing_requires_review, %{}}
      {:error, reason} -> {:no_row, %{reason: reason}}
    end
  end

  def observe(opts, %{from: :writing_pr} = ctx), do: observe_pr_writer(opts, ctx)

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

  defp observe_brief({:result, result}), do: {:brief_written, %{result: result}}
  defp observe_brief({:failure, event, reason}), do: {event, %{reason: reason}}
  defp observe_brief(_), do: nil

  defp research_revision(opts, ctx, questions) do
    with {:ok, %{research_review: review} = data} <-
           RepoFacts.research_send_back(opts, ctx.repo, ctx.ticket, questions),
         false <- Enum.any?(ctx.record.stages, &(Records.research_send_back(&1) == review)),
         %{worktree: :gone} = resources <-
           Records.research_resources(opts, ctx.repo, ctx.ticket, ctx.record) do
      {:ok, Map.put(data, :research_resources, resources)}
    else
      _ -> :unverified
    end
  end

  defp research_prepare_unknown(ctx),
    do:
      {:result_unknown,
       %{reason: "check interrupted research prepare or briefer for #{ctx.ticket}"}}

  defp observe_pr_writer(opts, ctx) do
    if Enum.any?(ctx.record.phase_runner, &publish_review_required?/1),
      do: {:routing_requires_review, %{}},
      else: observe_publish_result(opts, ctx)
  end

  defp publish_review_required?(row),
    do: match?(%{"kind" => "result", "worker" => "writer", "outcome" => "review-required"}, row)

  defp observe_publish_result(opts, ctx) do
    case job_result(opts, ctx, "writer", "publish", :phase_runner) do
      {:result, result} ->
        cond do
          recorded?(ctx, "writer", result, "pr-written") ->
            {:result_unknown, %{reason: "result unknown: check publication for #{ctx.ticket}"}}

          ctx.record.stage["to"] == "build" and not may_still_skip_review?(opts, ctx) ->
            {:routing_requires_review, %{}}

          true ->
            {:pr_written, %{result: result}}
        end

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        if ctx.record.stage["from"] == "try-it",
          do:
            {:result_unknown, %{reason: "no PR writer receipt after the try-it publish attempt"}}

      :waiting ->
        nil
    end
  end

  defp observe_mockups(opts, ctx) do
    report = get_in(ctx.record, [:fields, "Report"])
    key = report && Path.basename(report)
    dir = Packet.dir(ctx)
    pack = Path.join(dir, "evidence/design-pack.md")

    scope =
      Enum.filter(ctx.record.phase_runner, fn
        %{"inputs" => ["mockup images", ^key | _]} -> true
        _ -> false
      end)

    narrowed = put_in(ctx.record.phase_runner, scope)

    case job_result(opts, narrowed, "presenter", "mockup images", :phase_runner) do
      {:result, result} ->
        if ctx.record[:report?],
          do: {:reported, %{images: result}},
          else: wait_for_mockup_builder(opts, ctx)

      {:failure, event, reason} ->
        {event, %{reason: reason}}

      :not_started ->
        with "Design round: mockups only" <- get_in(ctx.record, [:fields, "Design"]),
             true <- is_binary(key),
             [_ | _] = captures <- Design.captures(ctx),
             :ok <- Design.current_captures(ctx, pack, captures),
             {:ok, head} <- head(opts, ctx) do
          {:images, %{head: head, captures: captures, pack: pack, key: key}}
        else
          _ -> wait_for_mockup_builder(opts, ctx)
        end

      :waiting ->
        nil
    end
  end

  defp wait_for_mockup_builder(opts, ctx) do
    case get_in(ctx.record, [:fields, "Terminal"]) do
      address when is_binary(address) -> builder_status(opts, ctx, address)
      _ -> {:result_unknown, %{reason: "design stage has no confirmed mockup launch"}}
    end
  end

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

  defp writer_result(opts, ctx, job), do: job_result(opts, ctx, "writer", job, :runner)

  defp job_result(opts, ctx, worker, job, scope) do
    record = Map.put(ctx.record, :runner, ctx.record[scope] || [])

    AgentResult.read(opts, %{ctx | record: record}, worker, fn row ->
      match?(%{"kind" => "agent", "worker" => ^worker, "inputs" => [^job | _]}, row)
    end)
  end

  defp phase_timeout(opts, ctx, reason) do
    now = Keyword.get(opts, :clock, &DateTime.utc_now/0).()
    deadline = Keyword.get(opts, :phase_timeout, 1800)

    case DateTime.from_iso8601(ctx.record.stage["at"] || "") do
      {:ok, at, _} ->
        if DateTime.diff(now, at, :second) >= deadline, do: {:timeout, %{reason: reason}}

      _ ->
        {:result_unknown, %{reason: reason}}
    end
  end

  defp try_result(opts, ctx, result) do
    reviewed = result.agent["head"]

    case String.split(result.text, ~r/\r?\n/, parts: 4) do
      ["Outcome: " <> outcome, "Head: " <> ^reviewed, "", evidence]
      when outcome in ["presented", "try_failed"] ->
        with true <- String.trim(evidence) != "",
             {:ok, current} <- head(opts, ctx) do
          data = %{result: result, head: reviewed}

          if outcome == "presented" and current == reviewed,
            do: {:presented, data},
            else: {:try_failed, data}
        else
          _ ->
            {:agent_failed, %{reason: "missing try-it evidence or branch head", result: result}}
        end

      _ ->
        {:agent_failed, %{reason: "invalid try-it outcome or head", result: result}}
    end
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
      data = %{result: result, head: head}

      if reviewed == head and reviewed == result.agent["head"] do
        case verdict do
          "pass" -> review_pass(opts, ctx, data)
          "findings" -> {:verdict_findings, data}
          "sent-back" -> {:verdict_sent_back, data}
        end
      else
        if ctx.from == :reviewing and
             (stale_results(ctx) < 1 or recorded?(ctx, "reviewer", result, "stale")) do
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

  defp review_pass(opts, %{from: :reviewing} = ctx, data) do
    case Design.ticket(opts, ctx.repo, ctx.ticket) do
      {:ok, shown} -> {:verdict_pass, Map.merge(data, Design.visibility(shown))}
      {:error, reason} -> {:no_row, %{reason: reason}}
    end
  end

  defp review_pass(_opts, _ctx, data), do: {:verdict_pass, data}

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

    visual =
      with false <- needs_review,
           {:ok, shown} <- Design.ticket(opts, repo, ticket) do
        Design.visibility(shown)
      else
        _ -> %{}
      end

    {:reported, Map.put(visual, :needs_review, needs_review)}
  end

  defp may_still_skip_review?(opts, ctx) do
    {:reported, data} = reported(opts, ctx.repo, ctx.ticket)
    BuildGuards.check(:review_not_required_and_non_visible, data, nil)
  end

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

  def run({:launch_prepare, _}, %{from: :reviewing, data: %{research_review: review}} = ctx, opts) do
    attempt = Records.research_attempt(ctx, review)

    with false <- Records.research_attempted?(ctx.record.phase_runner),
         {:ok, questions} <- RepoFacts.research_questions(opts, ctx.repo),
         {:ok, %{research_review: ^review}} <- research_revision(opts, ctx, questions),
         %{"Build name" => name, "Branch" => branch} <- ctx.record.fields,
         true <- Records.current?(ctx.repo, ctx.ticket, ctx.record),
         {:ok, _} <- runner(opts, ctx, "result", Map.delete(attempt, "kind")),
         true <- Records.appended_runner?(ctx.repo, ctx.ticket, ctx.record, attempt),
         {:ok, _} <-
           launch(opts, ctx, ["prepare", ctx.ticket, "--name", name, "--branch", branch]),
         {:ok, fields} <- Records.research_prepared(ctx, review, attempt) do
      {:ok, [], %{research_prepared: fields}}
    else
      _ ->
        {:error,
         {:result_unknown, "research prepare not confirmed for #{ctx.ticket} (#{review})"}}
    end
  end

  def run(
        {:start_briefer, _},
        %{from: :reviewing, data: %{research_prepared: fields, research_review: review}} = ctx,
        opts
      ) do
    with {:ok, line, _, shown} <- Design.initial(opts, ctx),
         {:ok, _} = started <-
           start_briefer(opts, ctx, fields, line, [fields["Brief"]], shown, review) do
      started
    else
      _ ->
        {:error,
         {:result_unknown, "research briefer not confirmed for #{ctx.ticket} (#{review})"}}
    end
  end

  def run({:start_briefer, _}, ctx, opts) do
    with {:ok, line, _, shown} <- Design.initial(opts, ctx),
         {:ok, fields} <- Packet.fields(ctx) do
      brief = Path.join(Packet.dir(ctx), Path.basename(fields["Brief"] || "brief.md"))
      start_briefer(opts, ctx, fields, line, [brief], shown)
    end
  end

  def run({:start_build_briefer, _}, ctx, opts) do
    with {:ok, line, %{picked: true}, shown} when line == ctx.data.design <-
           Design.initial(opts, ctx),
         {:ok, fields} <- Packet.fields(ctx) do
      start_briefer(opts, ctx, fields, line, ["picked build", line], shown)
    else
      _ -> {:error, {:agent_failed, "owner design decision changed before rebriefing"}}
    end
  end

  def run({:launch_prepare, _}, %{from: :rebriefing, data: %{result: result}} = ctx, opts) do
    with :ok <- unchanged(result),
         {:ok, line, %{picked: true}, _shown} <- Design.initial(opts, ctx),
         ["picked build", ^line | _] <- result.agent["inputs"],
         :ok <- Design.verify_fills(result.text, line),
         {:ok, %{"Build name" => name, "Branch" => branch}} <- Packet.fields(ctx),
         {:ok, _} <- record_result(opts, ctx, "briefer", result, "written") do
      launch(opts, ctx, [
        "prepare",
        ctx.ticket,
        "--name",
        name,
        "--branch",
        branch,
        "--from",
        result.path
      ])
      |> done()
    else
      error ->
        failure(
          error,
          {:agent_failed, "picked brief or current owner decision could not be verified"}
        )
    end
  end

  def run({:launch_design_round, _}, ctx, opts) do
    with false <- revision_attempted?(ctx),
         {:ok, ["--supersedes", _]} <- Design.filing_args(opts, ctx),
         {:ok, %{"Build name" => name, "Branch" => branch}} <- Packet.fields(ctx),
         {:ok, path} <- previous_mockup_fills(ctx),
         {:ok, _} <-
           runner(opts, ctx, "result", %{
             "worker" => "design-revision",
             "path" => path,
             "outcome" => "attempted"
           }) do
      launch(opts, ctx, ["go", ctx.ticket, "--name", name, "--branch", branch, "--from", path])
      |> done()
    else
      true -> {:error, {:result_unknown, "check the interrupted design revision launch"}}
      _ -> {:error, {:agent_failed, "no verified prior mockup fills for the requested revision"}}
    end
  end

  def run({:launch_fill, _}, %{from: :rebriefing, data: %{result: result}} = ctx, opts) do
    with :ok <- unchanged(result) do
      launch(opts, ctx, ["fill", ctx.ticket, "--from", result.path]) |> done()
    end
  end

  def run({:launch_fill, _}, %{from: :briefing, data: %{result: result}} = ctx, opts) do
    with :ok <- unchanged(result),
         {:ok, line, _, _shown} <- Design.initial(opts, ctx),
         :ok <- Design.verify_fills(result.text, line),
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

  def run({:launch_start, _}, %{from: from} = ctx, opts) when from in [:briefing, :rebriefing] do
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

  def run({:start_presenter_for_images, _}, ctx, opts) do
    worktree = get_in(ctx.record, [:fields, "Worktree"])
    terminal = get_in(ctx.record, [:fields, "Terminal"])

    inputs = [
      "mockup images",
      ctx.data.key,
      Packet.loop(ctx),
      ctx.data.pack,
      worktree,
      terminal | ctx.data.captures
    ]

    with true <- is_binary(worktree) and is_binary(terminal),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx),
         true <- Design.captures(ctx) == ctx.data.captures,
         :ok <- Design.current_captures(ctx, ctx.data.pack, ctx.data.captures) do
      start_worker(opts, ctx, "presenter", next_round(ctx, "presenter"), current, inputs)
    else
      _ -> {:error, {:agent_failed, "mockup captures or head changed before presenter start"}}
    end
  end

  def run({:start_mockup_reviewer, _}, ctx, opts) do
    result = ctx.data.images

    with :ok <- unchanged(result),
         :ok <- Design.verify_pins(ctx.ticket, result),
         {:ok, _} <- record_result(opts, ctx, "presenter", result, "images-published") do
      ctx = put_in(ctx.data[:image_result], result.path)
      start_reviewer(opts, ctx)
    else
      error -> failure(error, {:agent_failed, "invalid mockup images result"})
    end
  end

  def run({:start_design_question_writer, _}, ctx, opts) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx),
         true <- ctx.record.fields["Tickets"] == ctx.ticket,
         ["mockups", report, _loop, _brief, pack, pins] <- result.agent["inputs"],
         true <- reviewed_images?(ctx, report, pins),
         {:ok, _} <- Design.filing_args(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "reviewer", result, "pass") do
      inputs = ["design question", report, pins, result.path, pack]
      start_worker(opts, ctx, "writer", next_round(ctx, "writer"), current, inputs)
    else
      error ->
        failure(error, {:agent_failed, "cannot verify the reviewed design question inputs"})
    end
  end

  def run({:file_design_question, _}, %{data: %{result: result}} = ctx, opts) do
    expected = result.agent["head"]

    with ["design question", report, pins | _] <- result.agent["inputs"],
         :writing <- Design.draft_status(ctx.record.phase_runner, result.path),
         true <- ctx.record.fields["Tickets"] == ctx.ticket,
         {:ok, ^expected} <- head(opts, ctx),
         true <- reviewed_images?(ctx, report, pins),
         :ok <- unchanged(result),
         {:ok, supersedes} <- Design.filing_args(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "design-filing") do
      args = [ctx.ticket, "--draft", result.path, "--report", report] ++ supersedes

      with {:ok, %{stdout: stdout}} <- script(opts, ctx, "file-design-question.py", args),
           {:ok, %{"ticket" => ticket, "id" => id, "status" => "open"}} when ticket == ctx.ticket <-
             JSON.decode(stdout),
           true <- Design.confirmed_question?(opts, ctx, id),
           {:ok, _} <- record_result(opts, ctx, "writer", result, "design-open:" <> id) do
        {:ok, []}
      else
        {:failed, %{stderr: error}} ->
          {:error, {:agent_failed, "file_design_question: #{String.trim(error)}"}}

        _ ->
          {:error, {:result_unknown, "file_design_question did not confirm an open question"}}
      end
    else
      error ->
        failure(error, {:agent_failed, "file_design_question inputs could not be verified"})
    end
  end

  def run({:retire_design_round, _}, %{data: %{design_question: id, result: result}} = ctx, opts) do
    expected = result.agent["head"]

    with {:open, ^id} <- Design.draft_status(ctx.record.phase_runner, result.path),
         true <- ctx.record.fields["Tickets"] == ctx.ticket,
         {:ok, ^expected} <- head(opts, ctx),
         true <- Design.confirmed_question?(opts, ctx, id),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "design-retiring"),
         {:ok, _} <- closeout(opts, ctx, ["retire", ctx.ticket, "--design-round"]),
         {:ok, %{"Retiring design tip" => ^expected, "Worktree" => "/" <> _ = tree}} <-
           Packet.fields(ctx),
         {:error, :enoent} <- File.lstat(tree),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "design-retired") do
      {:ok, []}
    else
      {:failed, %{stderr: error}} ->
        {:error, {:result_unknown, "retire_design_round: #{String.trim(error)}"}}

      _ ->
        {:error, {:result_unknown, "retire_design_round has no confirmed retirement"}}
    end
  end

  def run({:launch_round, _}, %{from: :design_review} = ctx, opts),
    do: fix_round(opts, ctx, "findings", [])

  def run({:launch_round, _}, %{from: :trying} = ctx, opts) do
    result = ctx.data.result

    path =
      Path.join(Packet.dir(ctx), "evidence/runner-presenter-#{result.agent["round"]}-round.md")

    text =
      "## This round\nTry-it failed or its evidence no longer names the current head. Read #{result.path}, then correct any findings and report the new head for review and try-it.\n"

    with :ok <- unchanged(result),
         :ok <- clear(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "presenter", result, "try-failed"),
         :ok <- File.write(path, text, [:exclusive]) do
      launch(opts, ctx, ["round", ctx.ticket, "--from", path]) |> done()
    else
      error -> failure(error, error)
    end
  end

  def run({:start_answerer, _}, ctx, opts) do
    with {:ok, question, inputs} <- Question.packet(opts, ctx),
         {:ok, target} <- Question.target(opts, ctx) do
      ctx = Map.merge(ctx, %{question: question, relay_target: target})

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

  def run({:relay_answer, _}, ctx, opts), do: Question.relay(opts, ctx)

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

  def run({:log_try_it, _}, ctx, opts) do
    result = ctx.data.result

    with false <- recorded?(ctx, "reviewer", result, "pass"),
         :ok <- unchanged(result),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "reviewer", result, "pass") do
      stage(opts, ctx, "try-it", "review passed; preparing try-it", "head #{current}", [
        "--head",
        current,
        "--review-result",
        "pass",
        "--review-evidence",
        result.path
      ])
      |> done()
    else
      true -> {:error, {:result_unknown, "check whether review entered try-it before retrying"}}
      error -> failure(error, {:agent_failed, "review head changed before try-it"})
    end
  end

  def run({:start_presenter, _}, ctx, opts) do
    dir = Packet.dir(ctx)
    report = Path.basename(get_in(ctx.record, [:fields, "Report"]) || "report.md")
    worktree = get_in(ctx.record, [:fields, "Worktree"])

    inputs = [
      "try-it",
      Packet.loop(ctx),
      Path.join(dir, report),
      Path.join(dir, "walkthrough.json")
    ]

    inputs = if is_binary(worktree), do: inputs ++ [worktree], else: inputs

    start_worker(opts, ctx, "presenter", next_round(ctx, "presenter"), ctx.data.head, inputs)
  end

  def run({:log_publish, _}, %{from: :trying} = ctx, opts) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx),
         {:ok, _} <- record_result(opts, ctx, "presenter", result, "presented"),
         {:ok, ^current} <- head(opts, ctx) do
      stage(opts, ctx, "publish", "try-it presented", "head #{current}; #{result.path}", [])
      |> done()
    else
      error -> failure(error, {:agent_failed, "branch head changed before try-it was accepted"})
    end
  end

  def run({:start_pr_writer, _}, %{from: :building} = ctx, opts) do
    with {:ok, head} <- head(opts, ctx) do
      start_publish_writer(opts, ctx, head, [])
    end
  end

  def run({:start_pr_writer, _}, %{from: :trying, data: %{result: result}} = ctx, opts) do
    with :ok <- unchanged(result),
         {:ok, current} when current == ctx.data.head <- head(opts, ctx) do
      start_publish_writer(opts, ctx, current, [result.path])
    else
      error -> failure(error, {:agent_failed, "try-it evidence changed before PR writer start"})
    end
  end

  def run({:start_pr_writer, _}, ctx, opts),
    do: start_publish_writer(opts, ctx, ctx.data.head, [ctx.data.result.path])

  def run({:publish_with_brief_gates, _}, ctx, opts) do
    result = ctx.data.result

    with :ok <- unchanged(result),
         {:ok, title, body} <- pr_text(result.text),
         {:ok, gates} <- gates(ctx),
         :ok <- verify_try_it(opts, ctx, result.agent["head"]),
         :ok <- verify_writer_head(opts, ctx, result),
         :ok <- clear(opts, ctx),
         :ok <- write_pr(ctx, body),
         {:ok, _} <- record_result(opts, ctx, "writer", result, "pr-written") do
      case closeout(opts, ctx, ["publish", ctx.ticket, "--title", title | gates]) do
        {:ok, _} ->
          {:ok, []}

        {:failed, %{status: 1, stderr: "failed at gates " <> err}} ->
          [first | _] = String.split(err, "\n", parts: 2)

          if first ==
               "#{ctx.record.fields["Branch"]}: no review recorded for this head; run review before publishing" do
            with {:ok, _} <- record_result(opts, ctx, "writer", result, "review-required") do
              {:error, :routing_requires_review}
            else
              _ -> {:error, {:result_unknown, "could not record the publish routing refusal"}}
            end
          else
            {:ok, [], %{publish: :gate_failed}}
          end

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
      :stale -> {:error, :routing_requires_review}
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

  def run({:retire_research, _}, ctx, opts) do
    review = ctx.data[:research_review]
    fields = ctx.record.fields
    pending = Records.research_closeout(ctx.record.stage)

    # --review acts on the whole group. This runner only selects one ticket.
    with true <- RepoFacts.research_review_id?(review),
         [ticket] when ticket == ctx.ticket <- String.split(fields["Tickets"] || ""),
         true <- ctx.record.stage["to"] == "review" or pending == review,
         {:ok, questions} <- RepoFacts.research_questions(opts, ctx.repo),
         {:ok, %{research_review: ^review}} <-
           RepoFacts.research_accept(opts, ctx.repo, ctx.ticket, questions),
         true <- Records.current?(ctx.repo, ctx.ticket, ctx.record) do
      # Dispatch owns the receipts. Its --review retry can finish a partial
      # close-out, but we never invoke it once the matching end is on disk.
      result = closeout(opts, ctx, ["retire", ctx.ticket, "--review"])

      if Records.research_retired?(ctx.repo, ctx.ticket, review),
        do: {:ok, []},
        else:
          {:error,
           {:result_unknown,
            "research retirement has no matching end for #{ctx.ticket}: #{inspect(result, printable_limit: 150)}"}}
    else
      _ ->
        {:error, "research retirement no longer has a verified single-ticket Accept"}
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
             :instruct_stop,
             :instruct_resume,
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

  defp reviewed_images?(ctx, report, pins) when is_binary(report) and is_binary(pins) do
    with true <- Path.dirname(report) == Packet.dir(ctx),
         true <- Path.basename(report) == Path.basename(ctx.record.fields["Report"] || ""),
         true <- Path.dirname(pins) == Path.join(Packet.dir(ctx), "evidence"),
         true <- Regex.match?(~r/\Arunner-presenter-\d+-result\.md\z/, Path.basename(pins)),
         {:ok, reviewed} <- read_image_lines(report),
         {:ok, [_ | _] = published} <- read_image_lines(pins) do
      reviewed == published
    else
      _ -> false
    end
  end

  defp reviewed_images?(_, _, _), do: false

  defp read_image_lines(path) do
    with {:ok, %{type: :regular, size: size}} when size <= 1_048_576 <- File.lstat(path),
         {:ok, text} <- File.read(path),
         true <- String.valid?(text) do
      {:ok, text |> String.split(~r/\r?\n/) |> Enum.filter(&String.starts_with?(&1, "Image: "))}
    end
  end

  defp revision_attempted?(ctx) do
    Enum.any?(ctx.record.phase_runner, fn row ->
      match?(%{"kind" => "result", "worker" => "design-revision", "outcome" => "attempted"}, row)
    end)
  end

  defp previous_mockup_fills(ctx) do
    ctx.record.runner
    |> Enum.find_value(:not_found, fn
      %{"kind" => "result", "worker" => "briefer", "path" => path, "outcome" => "written"}
      when is_binary(path) ->
        prefix = Path.join(Packet.dir(ctx), "evidence")

        with true <- Path.dirname(path) == prefix,
             true <- Regex.match?(~r/\Arunner-briefer-\d+-result\.md\z/, Path.basename(path)),
             {:ok, %{type: :regular, size: size}} when size <= 1_048_576 <- File.lstat(path),
             {:ok, text} <- File.read(path),
             :ok <- Design.verify_fills(text, Design.mockups()) do
          {:ok, path}
        else
          _ -> nil
        end

      _ ->
        nil
    end)
  end

  defp start_briefer(opts, ctx, fields, line, job_inputs, shown, research_review \\ nil) do
    template = Path.join(Keyword.fetch!(opts, :dispatch), "../brief-template.md") |> Path.expand()

    ticket =
      "## Ticket record\n\n```json\n#{JSON.encode!(shown)}\n```\nRead the approved spec named in the ticket before filling."

    ticket =
      if research_review do
        ticket <>
          "\n\n## Research revision\n\nRead `docket question show #{research_review}`. " <>
          "Name that review in the brief and tell the builder to read and address every comment."
      else
        ticket
      end

    start_worker(
      opts,
      Map.merge(ctx, %{packet_evidence: ticket, design_line: line}),
      "briefer",
      next_round(ctx, "briefer"),
      fields["Base SHA"],
      job_inputs ++ [Packet.loop(ctx), template]
    )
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

      inputs =
        if ctx.to == :design_review do
          [
            "mockups",
            report,
            Packet.loop(ctx),
            brief,
            Path.join(dir, "evidence/design-pack.md"),
            ctx.data.image_result
          ]
        else
          [Packet.loop(ctx), brief, report, gates | logs]
        end

      start_worker(opts, ctx, "reviewer", round, head, inputs)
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
      case launch(opts, ctx, ["round", ctx.ticket, "--from", path | flags]) do
        {:failed, %{stderr: err}} when ctx.from == :design_review ->
          {:error, {:launch_failed, String.trim(err)}}

        reply ->
          done(reply)
      end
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

  defp try_head(opts, ctx) do
    with "head " <> evidence <- ctx.record.stage["evidence"],
         [expected, _path] <- String.split(evidence, "; ", parts: 2),
         true <- sha?(expected),
         {:ok, current} <- head(opts, ctx) do
      if current == expected, do: {:ok, expected}, else: :stale
    else
      _ -> {:error, "try-it receipt or branch head could not be verified"}
    end
  end

  defp verify_try_it(opts, ctx, writer_head) do
    case Design.ticket(opts, ctx.repo, ctx.ticket) do
      {:ok, %{"visual" => "no"}} -> :ok
      {:ok, _shown} -> verify_try_it_receipt(opts, ctx, writer_head)
      {:error, reason} -> {:error, {:agent_failed, reason}}
    end
  end

  defp verify_try_it_receipt(opts, ctx, writer_head) do
    with "try-it" <- ctx.record.stage["from"],
         {:ok, ^writer_head} <- try_head(opts, ctx),
         %{"round" => round} <-
           Enum.find(ctx.record.runner, fn row ->
             match?(
               %{
                 "kind" => "agent",
                 "worker" => "presenter",
                 "head" => ^writer_head,
                 "inputs" => ["try-it" | _]
               },
               row
             )
           end),
         path = Packet.result(ctx, "presenter", round),
         true <- ctx.record.stage["evidence"] == "head #{writer_head}; #{path}",
         true <- recorded?(ctx, "presenter", %{path: path}, "presented") do
      :ok
    else
      :stale -> :stale
      _ -> {:error, {:agent_failed, "no accepted try-it for the head being published"}}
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
    recorded =
      Enum.find_value(ctx.record[:runner] || [], 0, fn
        %{"kind" => "agent", "worker" => ^worker, "round" => round} when is_integer(round) ->
          round

        _ ->
          nil
      end)

    max(recorded, Packet.last_result_round(ctx, worker)) + 1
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
         {:ok, ctx} <- with_repo_notes(opts, ctx, worker),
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

  # Decision 28: a repo's note goes to the agent working its stage. The builder has no
  # packet of its own; the briefer writes its brief, so the briefer carries the builder's.
  @builder_stages ~w(prepare design build correct)

  defp with_repo_notes(opts, ctx, worker) do
    stages =
      if worker == "briefer",
        do: @builder_stages,
        else: List.wrap(Foreman.Runner.Build.stage_name(ctx[:to]))

    case RepoFacts.notes(opts, ctx.repo) do
      {:ok, notes} ->
        {:ok, Map.put(ctx, :repo_notes, Enum.filter(notes, fn {stage, _} -> stage in stages end))}

      {:error, {:repo_notes, reason}} ->
        {:error, {:agent_failed, "repo notes unavailable: #{reason}"}}
    end
  end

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
