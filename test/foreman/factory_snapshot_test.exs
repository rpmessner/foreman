defmodule Foreman.FactorySnapshotTest do
  use ExUnit.Case, async: true

  alias Foreman.FactorySnapshot

  test "the pinned checker names a removed blueprint edge" do
    assert_rejected(
      &String.replace(
        &1,
        ~r/^        - stage: review\n          when: Review is required[^\n]*\n/m,
        ""
      ),
      "row 15 (reported): no blueprint edge 'build' -> 'review'"
    )
  end

  test "the pinned checker names a new cross-stage row without an edge" do
    row = """
        - from: building
          event: jumped
          source: world
          to: merging
          effects: []
    """

    assert_rejected(
      &String.replace(&1, "\nx-house:\n", "\n" <> row <> "\nx-house:\n"),
      "row 49 (jumped): no blueprint edge 'build' -> 'integrate'"
    )
  end

  test "the pinned checker names a state that lost its stage" do
    assert_rejected(
      &String.replace(&1, "    build:\n      - building\n", "    build: []\n"),
      "state 'building' has no stage"
    )
  end

  test "generation check warns about live drift without rejecting pinned artifacts" do
    FactorySnapshot.with_pinned!(fn snapshot ->
      FactorySnapshot.in_temp_dir(fn checkout ->
        source = System.fetch_env!("FOREMAN_SKILLS_CHECKOUT")

        assert {_, 0} =
                 System.cmd("git", ["clone", "--shared", "--no-checkout", source, checkout],
                   stderr_to_stdout: true
                 )

        factory = Path.join(checkout, "factory/factory.yaml")
        File.mkdir_p!(Path.dirname(factory))
        live = snapshot.factory <> "\n# local drift\n"
        File.write!(factory, live)
        live_digest = Base.encode16(:crypto.hash(:sha256, live), case: :lower)

        assert {output, 0} = check_generation(checkout)
        assert output =~ "warning: live factory digest differs from the pin"
        assert output =~ "pinned #{snapshot.digest}"
        assert output =~ "live #{live_digest}"

        File.write!(factory, snapshot.factory)
        assert {output, 0} = check_generation(checkout)
        refute output =~ "warning: live factory digest differs from the pin"
      end)
    end)
  end

  defp check_generation(checkout) do
    System.cmd("mix", ["foreman.factory.generate", "--check"],
      env: [{"FOREMAN_SKILLS_CHECKOUT", checkout}, {"MIX_ENV", "test"}],
      stderr_to_stdout: true
    )
  end

  defp assert_rejected(mutate, diagnostic) do
    FactorySnapshot.with_pinned!(fn snapshot ->
      assert {_, 0} = FactorySnapshot.check(snapshot)
      modified = mutate.(snapshot.factory)
      refute modified == snapshot.factory
      File.write!(Path.join(snapshot.dir, "factory/factory.yaml"), modified)

      {output, status} = FactorySnapshot.check(snapshot)
      assert output =~ diagnostic
      assert status == 1
    end)
  end
end
