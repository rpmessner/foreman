defmodule Foreman.FactoryGeneratorTest do
  use ExUnit.Case, async: true

  alias Foreman.{BuildMachine, FactoryGenerator, FactorySnapshot}

  setup do
    [pin, _digest] = "factory.pin" |> File.read!() |> String.split()
    %{pin: pin}
  end

  test "pinned factory text generates byte-identical Elixir in blueprint order", %{pin: pin} do
    factory = pinned_blob!(pin, "factory/factory.yaml")
    parser = pinned_blob!(pin, "scripts/check_factory.py")
    {source, digest} = FactoryGenerator.generate(factory, pin, parser)

    assert source =~ "defmodule Foreman.BuildMachine do"
    assert source =~ "initial(:waiting)\n  state(:waiting)\n  state(:briefing)"
    assert source =~ "transition(:go_ready,"
    assert digest =~ ~r/\A[0-9a-f]{64}\z/
    assert {source, digest} == FactoryGenerator.generate(factory, pin, parser)
  end

  test "stale generated source reports the file and regeneration command" do
    FactorySnapshot.in_temp_dir(fn dir ->
      path = Path.join(dir, "build_machine.ex")
      File.write!(path, "stale committed bytes\n")

      assert FactoryGenerator.compare(path, "fresh bytes\n") ==
               {:error,
                "#{path} differs from pinned generation; run mix foreman.factory.generate"}

      assert File.read!(path) == "stale committed bytes\n"
      assert FactoryGenerator.compare(path, "stale committed bytes\n") == :ok
    end)
  end

  test "removing a generated transition fails FSM coverage", %{pin: pin} do
    factory = pinned_blob!(pin, "factory/factory.yaml")
    parser = pinned_blob!(pin, "scripts/check_factory.py")
    {source, _digest} = FactoryGenerator.generate(factory, pin, parser)

    {:defmodule, meta, [_name, [do: {:__block__, block_meta, declarations}]]} =
      Code.string_to_quoted!(source)

    kept =
      Enum.reject(declarations, fn
        {:transition, _, [:brief_written, opts]} -> opts[:from] == :briefing
        _ -> false
      end)

    assert length(kept) == length(declarations) - 1
    mutant = {:defmodule, meta, [CoverageProbe, [do: {:__block__, block_meta, kept}]]}

    assert_raise CompileError, ~r/no row for \(:briefing, :brief_written\)/, fn ->
      Code.compile_quoted(mutant, "missing_machine_row.ex")
    end
  end

  test "the generated machine exposes the pinned blob's SHA-256", %{pin: pin} do
    factory = pinned_blob!(pin, "factory/factory.yaml")
    expected = Base.encode16(:crypto.hash(:sha256, factory), case: :lower)

    assert BuildMachine.pin() == pin
    assert BuildMachine.digest() == expected
  end

  test "the machine keeps each blueprint actor and classifies its event" do
    sources = BuildMachine.__fsm__(:sources)
    rows = BuildMachine.__fsm__(:rows)

    for {event, actor, source} <- [
          {:go_ready, :world, :observed},
          {:brief_written, :agent, :observed},
          {:revise, :owner, :observed},
          {:started, :runner, :claimed}
        ] do
      assert sources[event] == source
      assert Enum.any?(rows, &(event in &1.events and &1.opts[:notes][:actor] == actor))
    end
  end

  test "unknown pairs hold only for observed events in active states" do
    assert BuildMachine.step(:building, :images, %{}) ==
             {:held, [log_hold: nil, docket_hold: nil, start_recovery: nil]}

    for {state, event} <- [building: :started, waiting: :images, done: :images] do
      assert BuildMachine.step(state, event, %{}) == {:error, {:invalid, state, event}}
    end

    assert [%{guard: :approve_names_current_head}, %{to: :held, opts: opts}] =
             BuildMachine.__fsm__(:choices)[{:awaiting_approve, :approved}]

    assert opts[:notes][:generated_from] == "spec row 35"
  end

  test "report guards are complementary and skip only for a known non-visible no-review build" do
    for routing <- [true, false, nil, 0], visible <- [true, false, nil] do
      data = %{needs_review: routing, visible: visible}
      skip? = routing === false and visible === false

      assert {BuildMachine.review_required_or_visible(data, nil),
              BuildMachine.review_not_required_and_non_visible(data, nil)} == {!skip?, skip?}

      expected =
        if skip?,
          do: {:writing_pr, [start_pr_writer: nil]},
          else: {:reviewing, [log_review: nil, start_reviewer: nil]}

      assert BuildMachine.step(:building, :reported, data) == expected
    end
  end

  test "research retirement requires a verified research label on this ticket" do
    for {shown, expected} <- [
          {%{"id" => "fm-1", "labels" => ["wayfinder:research"]}, true},
          {%{"id" => "fm-1", "labels" => ["code"]}, false},
          {%{"id" => "fm-1", "labels" => "wayfinder:research"}, false},
          {%{"id" => "fm-1"}, false},
          {%{"id" => "fm-2", "labels" => ["wayfinder:research"]}, false},
          {nil, false}
        ] do
      data = %{ticket: "fm-1", ticket_record: shown}
      assert BuildMachine.research_ticket(data, nil) == expected

      if expected do
        assert BuildMachine.step(:reviewing, :research_accepted, data) ==
                 {:closing, [retire_research: nil]}
      else
        assert {:held, _} = BuildMachine.step(:reviewing, :research_accepted, data)
      end
    end
  end

  test "research send-back requires affirmative absence of all three earlier resources" do
    absent = %{worktree: :gone, branch: :gone, terminal: :gone}
    assert BuildMachine.research_resources_retired(%{research_resources: absent}, nil)

    for key <- Map.keys(absent), invalid <- [:present, :unknown, nil, true] do
      refute BuildMachine.research_resources_retired(
               %{research_resources: Map.put(absent, key, invalid)},
               nil
             )
    end

    for key <- Map.keys(absent) do
      refute BuildMachine.research_resources_retired(
               %{research_resources: Map.delete(absent, key)},
               nil
             )
    end

    refute BuildMachine.research_resources_retired(%{}, nil)
  end

  test "a passing regate retries approval without a regate effect" do
    assert BuildMachine.step(:merging, :merge_failed, %{clear: true, regate: "pass"}) ==
             {:merging, [approved: nil]}
  end

  test "owner resume requires this build's completed stop and a later pending resume" do
    stop = "123456abcdef"

    facts = %{
      ticket: "fm-1",
      build: %{terminal: "t9", round: 2},
      hold: %{"cause" => "owner", "fact" => "stop instruction #{stop}", "state" => "building"},
      docket_hold: %{"waits_on" => "instruction:#{stop}"},
      stop: %{
        id: stop,
        ticket: "fm-1",
        kind: "stop",
        terminal: "t9",
        round: 2,
        status: "done",
        last: 2
      },
      resume: %{id: "abcdef123456", ticket: "fm-1", kind: "resume", status: "acting", first: 3},
      newer_stop?: false,
      return_to: :building
    }

    assert {:building, [instruct_resume: nil, log_recovery: nil]} =
             BuildMachine.step(:held, :owner_resume, facts)

    for bad <- [
          %{facts | docket_hold: nil},
          %{facts | docket_hold: %{"waits_on" => "instruction:000000000000"}},
          %{facts | stop: %{facts.stop | status: "acting"}},
          %{facts | build: %{terminal: "t9", round: 3}},
          %{facts | resume: %{facts.resume | first: 1}},
          %{facts | resume: %{facts.resume | ticket: "fm-2"}},
          %{facts | resume: %{facts.resume | status: "done"}},
          %{facts | newer_stop?: true},
          %{facts | return_to: :correcting},
          Map.delete(facts, :newer_stop?)
        ] do
      refute Foreman.BuildGuards.check(:matching_owner_stop, bad, nil)
      refute match?({:building, _}, BuildMachine.step(:held, :owner_resume, bad))
    end
  end

  test "agent recovery resumes at the interrupted state" do
    assert BuildMachine.step(:held, :recovery_resume, %{return_to: :reviewing, target: :reviewing}) ==
             {:reviewing, [docket_release: nil, log_recovery: nil]}
  end

  test "agent recovery cannot resume at an end state" do
    assert BuildMachine.step(:held, :recovery_resume, %{return_to: :done, target: :done}) ==
             {:error, {:invalid_destination, :return_to, :done}}
  end

  defp pinned_blob!(pin, path) do
    checkout = System.fetch_env!("FOREMAN_SKILLS_CHECKOUT")

    assert {bytes, 0} =
             System.cmd("git", ["--no-replace-objects", "-C", checkout, "show", "#{pin}:#{path}"])

    bytes
  end
end
