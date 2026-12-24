defmodule Foreman.BuildModelTlcTest do
  use ExUnit.Case

  alias Foreman.{BuildMachine, BuildModel, BuildModelCheck}

  @tag :tmp_dir
  test "missing TLC fails with setup instructions", %{tmp_dir: dir} do
    assert {:error, message} =
             BuildModelCheck.check("unused", %{"TLA2TOOLS" => Path.join(dir, "missing.jar")})

    assert message =~ "TLA2TOOLS"
    assert message =~ "tla2tools.jar"
    assert message =~ "Install"
  end

  @tag :tmp_dir
  test "missing Java fails with setup instructions", %{tmp_dir: dir} do
    jar = Path.join(dir, "tla2tools.jar")
    File.touch!(jar)

    assert {:error, message} =
             BuildModelCheck.check("unused", %{
               "TLA2TOOLS" => jar,
               "JAVA" => Path.join(dir, "missing-java")
             })

    assert message =~ "JAVA"
    assert message =~ "Java 11+"
  end

  test "the generated table satisfies all rules without deadlock" do
    assert {:ok, output} = BuildModelCheck.check(BuildModel.render_pinned!())
    assert output =~ "Model checking completed. No error has been found."
  end

  for {mutant, rule, steps} <- [
        {:merge_without_approve, "MergeOnlyApprovedHead", 8},
        {:visible_skips_design, "VisibleDesignFirst", 4},
        {:visible_skips_try_it, "VisibleTriedBeforePublish", 13},
        {:keeps_changed_head, "PublishOnlyReviewedHead", 8},
        {:required_report_skips_review, "PublishOnlyReviewedHead", 5},
        {:report_straight_to_approval, "StepsFollowBlueprint", 5},
        {:select_without_go, "NoBuildWithoutGo", 1},
        {:recovery_by_edge, "VisibleDesignFirst", 4},
        {:recovery_by_stage_row, "VisibleDesignFirst", 6}
      ] do
    test "#{mutant} breaks #{rule}" do
      rows = BuildMachine.__fsm__(:rows)
      model = render_mutant(rows, unquote(mutant))
      assert_break(model, unquote(rule), unquote(steps))
    end
  end

  test "owner resume cannot advance without a matching stop or change the return state" do
    rows = BuildMachine.__fsm__(:rows)

    for mutate <- [
          &%{&1 | guard: nil},
          &%{&1 | to: :building}
        ] do
      model = BuildModel.render_pinned!(change(rows, :held, :owner_resume, mutate))
      assert_break(model, "OwnerResumeMatchesStop")
    end
  end

  test "an unguarded research close-out bypasses publish and merge for a code ticket" do
    rows = BuildMachine.__fsm__(:rows)

    model =
      BuildModel.render_pinned!(change(rows, :reviewing, :research_accepted, &%{&1 | guard: nil}))

    assert_break(model, "CloseoutRequiresMergeOrResearchAccept")
  end

  for guard <- [:research_ticket, :research_resources_retired] do
    test "research prepare fails the retirement rule without #{guard}" do
      rows = BuildMachine.__fsm__(:rows)

      model =
        BuildModel.render_pinned!(
          change(rows, :reviewing, :research_sent_back, fn row ->
            %{row | guard: List.wrap(row.guard) -- [unquote(guard)]}
          end)
        )

      assert_break(model, "ResearchPrepareRequiresRetiredResearch")
    end
  end

  test "abandoning without docket's pending abandonment breaks its rule" do
    rows = BuildMachine.__fsm__(:rows)

    unguarded =
      Enum.map(rows, fn
        %{to: :abandoned, guard: :pending_abandon_for_current_build} = row ->
          %{row | guard: nil}

        row ->
          row
      end)

    refute unguarded == rows
    assert_break(BuildModel.render_pinned!(unguarded), "AbandonRequiresPendingAbandonment")
  end

  test "letting the no-review route bypass visibility violates both publish rules" do
    model = BuildModel.render_pinned!()
    guard = ~s|MaySkipReview(payload) == payload = "not_required"|
    assert model =~ guard <> " /\\ ~visible"
    mutant = String.replace(model, guard <> " /\\ ~visible", guard)

    assert_break(mutant, "PublishOnlyReviewedHead")
    assert_break(mutant, "VisibleTriedBeforePublish")
  end

  for mutant <- [:recovery_by_edge, :recovery_by_stage_row] do
    test "#{mutant} can bypass review and try-it" do
      model = render_mutant(BuildMachine.__fsm__(:rows), unquote(mutant))
      assert_break(model, "PublishOnlyReviewedHead")
      assert_break(model, "VisibleTriedBeforePublish")
    end
  end

  for {key, value, message} <- [
        {:events, [:new_event], "unknown model event"},
        {:guard, :new_guard, "unknown model guard"}
      ] do
    test "a new #{key} without a model meaning fails by name" do
      rows = BuildMachine.__fsm__(:rows)

      model =
        BuildModel.render_pinned!(
          change(rows, :waiting, :go_ready, &Map.put(&1, unquote(key), unquote(value)))
        )

      assert {:error, output} = BuildModelCheck.check(model)
      assert output =~ unquote(message), output
      assert output =~ unquote(value) |> List.wrap() |> hd() |> Atom.to_string()
    end
  end

  defp assert_break(model, rule, steps \\ nil) do
    cfg = "SPECIFICATION Spec\nINVARIANT #{rule}\n"
    assert {:error, out} = BuildModelCheck.check(model, System.get_env(), cfg)
    assert out =~ "Invariant #{rule} is violated.", out
    if steps, do: assert(length(Regex.scan(~r/^State \d+:/m, out)) - 1 == steps, out)
  end

  defp render_mutant(rows, :recovery_by_edge) do
    mutate_recovery(rows, "", "payload = ret \\/ EdgeRecovery(payload)")
  end

  defp render_mutant(rows, :recovery_by_stage_row) do
    clauses =
      for row <- rows,
          row.kind == :transition,
          is_atom(row.to) and row.to != :stay,
          notes = row.opts[:notes],
          is_nil(notes[:generated_from]) and is_nil(notes[:via]),
          state <- row.from_states,
          event <- row.events do
        from = inspect(to_string(state))
        to = inspect(to_string(row.to))
        facts = ~s|Payloads("#{event}")|
        guards = Enum.map_join(List.wrap(row.guard), " /\\ ", &~s|GuardValues(fact)["#{&1}"]|)
        guards = if guards == "", do: "TRUE", else: guards
        reenter = if notes[:reenter], do: "TRUE", else: "FALSE"

        "  \\/ /\\ #{from} \\notin Interrupts /\\ #{to} \\notin Interrupts\n" <>
          "     /\\ StageOf(#{from}, ret) = StageOf(st, ret) /\\ payload = #{to}\n" <>
          "     /\\ (StageOf(#{from}, ret) # StageOf(#{to}, ret) \\/ #{reenter})\n" <>
          "     /\\ (\\E fact \\in #{facts}: #{guards})\n"
      end

    witness = "StageRow(payload) ==\n  \\/ FALSE\n" <> (clauses |> Enum.uniq() |> Enum.join())

    mutate_recovery(
      rows,
      witness,
      "payload = ret \\/ (EdgeRecovery(payload) /\\ StageRow(payload))"
    )
  end

  defp render_mutant(rows, mutant) do
    mutated =
      case mutant do
        :merge_without_approve ->
          change(rows, :awaiting_approve, :approved, &%{&1 | guard: nil})

        :visible_skips_design ->
          change(rows, :launching, :started, &%{&1 | guard: :clear}, :building)

        :visible_skips_try_it ->
          change(rows, :reviewing, :verdict_pass, &%{&1 | to: :writing_pr}, :trying)

        :keeps_changed_head ->
          change(
            rows,
            :awaiting_approve,
            :head_changed,
            &[
              %{&1 | to: :awaiting_approve, events: [:head_changed]},
              %{&1 | events: [:sent_back]}
            ]
          )

        :required_report_skips_review ->
          change(rows, :building, :reported, &%{&1 | to: :writing_pr}, :reviewing)

        :report_straight_to_approval ->
          change(rows, :building, :reported, &%{&1 | to: :awaiting_approve}, :reviewing)

        :select_without_go ->
          change(rows, :waiting, :go_ready, &%{&1 | guard: nil})
      end

    BuildModel.render_pinned!(mutated)
  end

  defp mutate_recovery(rows, witness, guard) do
    rows =
      change(rows, :held, :recovery_resume, fn %{to: {:data, :return_to, allowed}} = row ->
        %{row | to: {:data, :target, allowed}}
      end)

    ordinary = "Guard(name, payload) == GuardValues(payload)[name]"
    model = BuildModel.render_pinned!(rows)
    [before, after_guard] = String.split(model, ordinary)

    before <>
      "EdgeRecovery(payload) == <<StageOf(st, ret), StageOf(payload, ret)>> \\in Edges\n" <>
      witness <>
      "Guard(name, payload) == IF name = \"return_to_only\" THEN #{guard}\n" <>
      "  ELSE GuardValues(payload)[name]" <> after_guard
  end

  defp change(rows, from, event, mutate, to \\ nil) do
    [match] =
      Enum.filter(rows, &(&1.from == from and event in &1.events and (is_nil(to) or &1.to == to)))

    Enum.flat_map(rows, fn row -> if row == match, do: List.wrap(mutate.(row)), else: [row] end)
  end
end
