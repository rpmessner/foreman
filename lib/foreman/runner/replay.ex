defmodule Foreman.Runner.Replay do
  @moduledoc false

  alias Foreman.BuildMachine
  alias Foreman.Runner.{Commands, History, Records}

  # Coordinator stages fold internal steps together. These are the inputs at the
  # boundary, not another transition table: BuildMachine alone chooses the next state.
  @boundary %{
    "prepare" => {:launching, :started},
    "build" => {:building, :reported},
    "correct" => {:correcting, :reported},
    "publish" => {:publishing, :published},
    "merge-approval" => {:awaiting_approve, :approved},
    "integrate" => {:merging, :merge_verified},
    "close-out" => {:closing, :retired}
  }
  @factory_stage %{
    briefing: "prepare",
    launching: "prepare",
    designing: "design",
    design_review: "design",
    writing_design_question: "design",
    filing_design_question: "design",
    design_pick: "design",
    rebriefing: "design",
    relaunching: "design",
    building: "build",
    reviewing: "review",
    correcting: "correct",
    trying: "try-it",
    writing_pr: "publish",
    publishing: "publish",
    awaiting_approve: "merge-approval",
    merging: "integrate",
    closing: "close-out",
    done: "end",
    abandoned: "end"
  }
  @review_events %{
    "pass" => :verdict_pass,
    "findings" => :verdict_findings,
    "sent-back" => :verdict_sent_back
  }
  @approval_reasons ["owner approved this head", "docket carried owner approval to this head"]
  @verified_merge "merge verified on the base branch"
  @head ~r/\b[0-9a-f]{40}\b/
  @pull ~r{https://github\.com/[\w.-]+/[\w.-]+/pull/[0-9]+\b}
  @doc_name ~r/\b(review(?:-r[0-9]+)?\.md)\b/
  @empty %{previous: nil, checks: %{}, hold: nil, recovery: nil}

  def contexts(history) do
    {rows, _} = Enum.map_reduce(history.log, @empty, &context/2)
    Enum.reject(rows, &is_nil/1)
  end

  defp context(%{"kind" => "check", "stage" => stage, "check" => kind} = row, ctx),
    do: {nil, put_in(ctx.checks[{stage, kind}], row)}

  @abandon_recorded %{abandon_recorded: true}
  @abandon_facts ["historical owner abandonment not independently recoverable"]

  defp context(%{"kind" => "event", "event" => "hold"} = hold, ctx),
    do: {nil, %{ctx | hold: hold, recovery: nil}}

  defp context(%{"kind" => "event", "event" => "recovery", "outcome" => outcome} = row, ctx)
       when outcome in ["resume", "abandon"],
       do: {nil, %{ctx | recovery: row}}

  defp context(row, ctx) do
    if History.stage?(row) do
      ctx = if row["from"] == "start", do: @empty, else: ctx
      remaining_hold = if ctx.recovery || row["to"] == "end", do: nil, else: ctx.hold
      {{row, ctx}, %{ctx | previous: row, checks: %{}, hold: remaining_hold, recovery: nil}}
    else
      {nil, ctx}
    end
  end

  def predict(stage, ctx, docket, {_, _, ticket} = location, digest_matches?) do
    {visible, specified, visibility_facts} = visibility(docket)
    clear = is_nil(ctx.hold) or resumed?(ctx)

    data = %{
      clear: clear,
      visible: visible,
      specified: specified,
      digest_matches: digest_matches?
    }

    {state, event, extra, facts} = input(stage, ctx, location)

    facts =
      if event == :go_ready,
        do: facts ++ ["compiled digest currently matches #{digest_matches?}"],
        else: facts

    {routing, routing_facts} = report_routing(stage, docket, visible)
    data = data |> Map.merge(extra) |> Map.merge(routing)

    data =
      if data[:abandon_recorded], do: Map.merge(data, recorded_abandon(ticket)), else: data

    data =
      if event in [:research_accepted, :research_sent_back],
        do: Map.merge(data, %{ticket: ticket, ticket_record: docket}),
        else: data

    to =
      if state && event do
        case BuildMachine.step(state, event, data) do
          {:held, _} when event == :recovery_resume -> nil
          {:held, _} -> @factory_stage[data[:return_to] || state]
          {:error, _} -> nil
          {next, _} -> project(next, event, stage["from"])
        end
      end

    {to,
     [
       "input #{event || "unrecognised"}",
       "state #{state || "unrecoverable"}",
       "clear #{clear}" | visibility_facts ++ facts ++ routing_facts
     ]}
  end

  # A logged end cannot be checked against docket afterwards: the record stands in for
  # the typed abandonment the guard needs, as recorded launches do for Go.
  defp recorded_abandon(ticket) do
    build = %{brief: "/recorded", terminal: "recorded"}

    %{
      ticket: ticket,
      build: build,
      abandon: %{
        "kind" => "abandon",
        "state" => "pending",
        "ticket" => ticket,
        "id" => "recorded",
        "reason" => "recorded",
        "acceptance" => "recorded",
        "build" => %{"brief" => build.brief, "terminal" => build.terminal}
      }
    }
  end

  defp project(:briefing, :go_ready, "start"), do: "select"
  defp project(state, _event, _from), do: @factory_stage[state]

  defp input(row, ctx, location) do
    cond do
      ctx.hold && ctx.recovery && not resumed?(ctx) ->
        recovery_input(ctx)

      ctx.hold && is_nil(ctx.recovery) ->
        {state, event, data, facts} = stage_input(row, ctx, location)
        {:held, event, Map.put(data, :return_to, state), ["hold still recorded" | facts]}

      true ->
        stage_input(row, ctx, location)
    end
  end

  defp recovery_input(%{recovery: %{"outcome" => "abandon"}}),
    do: {:held, :abandoned, @abandon_recorded, ["recovery abandoned" | @abandon_facts]}

  defp recovery_input(ctx) do
    {source, target} = recovery_states(ctx)

    {:held, :recovery_resume, %{return_to: source, target: target},
     ["recovery target #{target || "unrecoverable"}"]}
  end

  defp resumed?(%{hold: %{}, recovery: %{"outcome" => "resume"}} = ctx) do
    {:held, :recovery_resume, %{return_to: source} = data, _facts} = recovery_input(ctx)
    match?({^source, _}, BuildMachine.step(:held, :recovery_resume, data))
  end

  defp resumed?(_), do: false

  defp recovery_states(ctx) do
    interrupted = ctx.hold["state"]
    resume_at = ctx.recovery["resume_at"]
    source = named_state(interrupted) || default_state(interrupted || ctx.hold["stage"])

    target =
      named_state(resume_at) ||
        if(@factory_stage[source] == resume_at, do: source, else: default_state(resume_at))

    {source, target}
  end

  defp named_state(name) do
    Enum.find(Map.keys(@factory_stage), &(Atom.to_string(&1) == name))
  end

  defp default_state(stage),
    do:
      elem(Map.get(@boundary, stage, {nil, nil}), 0) ||
        %{"design" => :designing, "review" => :reviewing, "try-it" => :trying, "end" => :done}[
          stage
        ]

  defp stage_input(%{"from" => "start"} = row, _, _) do
    selected =
      String.starts_with?(row["reason"] || "", "Go ticket selected") and
        String.contains?(row["evidence"] || "", "launch.py go")

    data = %{go: selected, unclaimed: selected, slot_free: selected}

    {:waiting, :go_ready, data,
     [
       "selection launch recorded #{selected}",
       "historical Go, claim and capacity not independently recoverable"
     ]}
  end

  # launch.py logs select and prepare in the same procedure. Row 1 reaches prepare
  # via select; the select→prepare observation does not establish brief_written.
  defp stage_input(%{"from" => "select"}, %{previous: %{"from" => "start"} = previous}, location),
    do: stage_input(previous, @empty, location)

  defp stage_input(%{"from" => from, "to" => "end", "reason" => reason}, _, _)
       when reason in ["abandoned", "owner abandoned", "retired without a pull request"],
       do:
         {default_state(from), :abandoned, @abandon_recorded,
          ["abandon recorded" | @abandon_facts]}

  defp stage_input(%{"from" => from, "reason" => @verified_merge}, _, _)
       when from != "merge-approval",
       do: {default_state(from), :merge_verified, %{}, ["merge verification logged"]}

  defp stage_input(%{"from" => "review", "to" => "prepare"} = row, _, _) do
    case Records.research_send_back(row) do
      nil ->
        {:reviewing, nil, %{}, ["no recorded research send-back"]}

      review ->
        # The dispatch move attests the pre-prepare resource checks. Current resources
        # may already belong to the fresh build, so inspecting them cannot replay this move.
        {:reviewing, :research_sent_back,
         %{research_resources: %{worktree: :gone, branch: :gone, terminal: :gone}},
         ["research send-back recorded: #{review}", "dispatch recorded prior resources retired"]}
    end
  end

  defp stage_input(%{"from" => "review", "to" => "close-out"} = row, _, _) do
    case Records.research_closeout(row) do
      nil -> {:reviewing, nil, %{}, ["no recorded research acceptance"]}
      review -> {:reviewing, :research_accepted, %{}, ["research acceptance recorded: #{review}"]}
    end
  end

  defp stage_input(%{"from" => "review"} = row, ctx, location) do
    {verdict, facts} = review_verdict(row, ctx, location)
    {:reviewing, @review_events[verdict], %{}, facts}
  end

  defp stage_input(%{"from" => "design", "to" => "build"} = row, _, _) do
    # Only the design-gated coordinator move attests the pick and relaunch.
    picked = row["gate"] == "design-question"

    facts =
      if picked, do: ["design gate recorded true"], else: inferred("design gate recorded false")

    {if(picked, do: :relaunching, else: :launching), :started, %{picked: picked}, facts}
  end

  defp stage_input(%{"from" => "design", "to" => "design", "reason" => reason}, _, _)
       when is_binary(reason) do
    if String.contains?(reason, "another round"),
      do: {:design_pick, :revise, %{}, ["another design round requested"]},
      else:
        {:design_review, :verdict_findings, %{},
         inferred("design findings implied by another round; historical verdict unavailable")}
  end

  defp stage_input(%{"from" => "try-it", "to" => to}, _, _) do
    event = %{"build" => :try_failed, "publish" => :presented}[to]
    fact = "try-it result implied by stage log"
    {:trying, event, %{}, if(event, do: inferred(fact), else: [fact])}
  end

  defp stage_input(%{"from" => "publish", "to" => "review"}, ctx, _) do
    case ctx.checks[{"publish", "gate"}] do
      %{"result" => "fail"} ->
        {:publishing, :gate_failed, %{}, ["publish gate failed"]}

      _ ->
        {:publishing, :conflict, %{},
         inferred("publish returned to review; gate/conflict not independently recoverable")}
    end
  end

  defp stage_input(%{"from" => "merge-approval", "to" => "review"} = row, ctx, _) do
    changed = head(row) && head(ctx.previous) && head(row) != head(ctx.previous)

    cond do
      changed ->
        {:awaiting_approve, :head_changed, %{},
         ["return to review recorded", "published head changed"]}

      approval_regate(ctx) == "fail" ->
        current = head(ctx.previous)

        {:awaiting_approve, :approval_gates_stale,
         %{current_head: current, approved_head: current, regate: "fail"},
         ["return to review recorded", "regate fail" | inferred("approval implied by the regate")]}

      row["reason"] == "review sent the work back to build" ->
        {:awaiting_approve, :sent_back, %{},
         ["return to review recorded", "send-back reason logged"]}

      true ->
        {:awaiting_approve, :sent_back, %{}, inferred("return to review recorded")}
    end
  end

  defp stage_input(%{"from" => "merge-approval"} = row, ctx, _) do
    current = head(ctx.previous)
    pull = pull(row)
    matching_pull? = not is_nil(pull) and pull == pull(ctx.previous)

    {approved, inference_facts} =
      cond do
        matching_pull? and row["reason"] in @approval_reasons ->
          {head(row), []}

        matching_pull? and row["to"] == "integrate" and row["reason"] == @verified_merge and
          not is_nil(current) and
            match?(%{"from" => "publish", "to" => "merge-approval"}, ctx.previous) ->
          {current, inferred("approval inferred from verified merge catch-up row")}

        true ->
          {nil, []}
      end

    facts = [
      "approval head #{approved || "unrecoverable"}",
      "published head #{current || "unrecoverable"}" | inference_facts
    ]

    if row["to"] == "integrate" and approval_regate(ctx) == "pass" do
      {:awaiting_approve, :approval_gates_stale,
       %{current_head: current, approved_head: approved, regate: "pass"}, ["regate pass" | facts]}
    else
      {:awaiting_approve, :approved, %{current_head: current, approved_head: approved}, facts}
    end
  end

  defp stage_input(%{"from" => "integrate", "to" => "review"}, ctx, _) do
    regate = get_in(ctx.checks, [{"integrate", "gate"}, "result"])
    {:merging, :merge_failed, %{regate: regate}, inferred("regate #{regate || "unrecoverable"}")}
  end

  defp stage_input(%{"from" => "prepare"}, _, _),
    do:
      {:launching, :started, %{},
       ["start recorded; historical brief and design pick not independently recoverable"]}

  defp stage_input(%{"from" => "build", "to" => "publish"}, _, _),
    do: {:building, :reported, %{}, []}

  defp stage_input(%{"from" => from, "to" => "review"} = row, _, location)
       when from in ["build", "correct"] do
    {state, event} = @boundary[from]
    {state, event, %{}, report_facts(row, location)}
  end

  defp stage_input(%{"from" => from, "to" => to} = row, _, _)
       when {from, to} in [
              {"publish", "merge-approval"},
              {"integrate", "close-out"},
              {"close-out", "end"}
            ] do
    {state, event} = @boundary[from]
    fact = "outcome recorded by coordinator"

    recorded_reason = %{
      "publish" => "pull request open for the owner's Approve",
      "close-out" => "build retired"
    }

    facts =
      if recorded_reason[from] && row["reason"] == recorded_reason[from],
        do: [fact],
        else: inferred(fact)

    {state, event, %{}, facts}
  end

  defp stage_input(%{"from" => from}, _, _),
    do: {default_state(from), nil, %{}, ["no recorded input for this change"]}

  defp report_routing(%{"from" => "build", "to" => "publish"} = row, docket, visible) do
    # Dispatch writes this reason and head only after gates pass on the skip path.
    # It does not persist the Docket reply, so never use today's routing as proof.
    if visible == false and is_binary(head(row)) and row["reason"] == "gates pass; publishing" and
         Regex.match?(~r/^## Visual change[ \t]*\r?\n\s*No[ \t]*\r?$/m, docket["body"] || "") do
      {%{needs_review: false},
       inferred("no review implied by dispatch's skip reason; routing not recorded")}
    else
      {%{}, ["no recoverable routing that justifies skipping review"]}
    end
  end

  defp report_routing(_, _, _), do: {%{}, []}

  defp visibility(%{"labels" => labels} = docket) when is_list(labels) do
    specified =
      Regex.match?(
        ~r/^## Visual change\s*\n\s*Specified[ \t]*\r?\n[ \t]*> [^\r\n]/m,
        docket["body"] || ""
      )

    visible = "design" in labels or specified
    {visible, specified, ["visible #{visible} (current ticket; past labels not recoverable)"]}
  end

  defp visibility(_), do: {nil, nil, ["visibility unrecoverable: ticket labels unavailable"]}

  defp review_verdict(row, ctx, location) do
    check = ctx.checks[{"review", "review"}]
    expected = head(row) || head(ctx.previous)

    cond do
      check && expected && head(check) != expected ->
        {nil, ["recorded review check names a different head"]}

      check ->
        {check["result"], ["verdict #{check["result"]} (stage check)"]}

      verdict = linked_verdict(row, expected, location) ->
        {verdict, ["verdict #{verdict} (linked review document)"]}

      verdict =
          %{
            "correct" => "findings",
            "build" => "sent-back",
            "publish" => "pass",
            "try-it" => "pass"
          }[row["to"]] ->
        {verdict,
         inferred(
           "verdict #{verdict} implied by next stage; historical review document unavailable"
         )}

      true ->
        {nil, ["verdict unrecoverable"]}
    end
  end

  defp linked_verdict(row, expected, {opts, repo, ticket}) when is_binary(expected) do
    with [_, name] <- Regex.run(@doc_name, row["evidence"] || ""),
         path = Path.join([repo, "builds", ticket, name]),
         {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, %{"verdict" => verdict, "ticket" => ^ticket, "head" => ^expected}} <-
           Commands.yaml(opts, repo, path, "parse_frontmatter"),
         true <- Map.has_key?(@review_events, verdict) do
      verdict
    else
      _ -> nil
    end
  end

  defp linked_verdict(_, _, _), do: nil

  defp report_facts(row, {_opts, repo, ticket}) do
    case Regex.run(~r/\b(report(?:-r[0-9]+)?\.md)\b/, row["evidence"] || "") do
      [_, name] ->
        if match?(
             {:ok, %{type: :regular}},
             File.lstat(Path.join([repo, "builds", ticket, name]))
           ),
           do: ["report #{name} linked and present; original contents cannot be verified"],
           else: inferred("report recorded, but linked document unavailable")

      _ ->
        inferred("reported input implied by review entry; historical report not linked")
    end
  end

  # closeout.py regate logs its gate check under the stage it ran in.
  defp approval_regate(ctx) do
    case ctx.checks[{"merge-approval", "gate"}] do
      %{"result" => result} = check when result in ["pass", "fail"] ->
        if head(check) == head(ctx.previous), do: result

      _ ->
        nil
    end
  end

  defp inferred(fact), do: [History.destination_inference_fact(), fact]

  defp head(nil), do: nil
  defp head(row), do: first_match(@head, row["head"] || row["evidence"] || "")
  defp pull(nil), do: nil
  defp pull(row), do: first_match(@pull, row["evidence"] || "")

  defp first_match(regex, value) when is_binary(value),
    do: Enum.at(Regex.run(regex, value) || [], 0)

  defp first_match(_, _), do: nil
end
