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
      "row 47 (jumped): no blueprint edge 'build' -> 'integrate'"
    )
  end

  test "the pinned checker names a state that lost its stage" do
    assert_rejected(
      &String.replace(&1, "    build:\n      - building\n", "    build: []\n"),
      "state 'building' has no stage"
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
