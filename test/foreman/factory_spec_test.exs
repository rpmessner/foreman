defmodule Foreman.FactorySpecTest do
  use ExUnit.Case, async: true

  alias Foreman.FactorySpec

  @fixtures Path.expand("../fixtures/ofs", __DIR__)

  test "loads a minimal factory without a blueprint" do
    assert {:ok, factory} = load("minimal")
    assert factory.manifest["name"] == "minimal"
    refute Map.has_key?(factory.manifest, "blueprint")

    assert factory.workers["lead"] == %{
             frontmatter: %{"workerRole" => "foreman"},
             prompt: "Coordinate the work.\n"
           }
  end

  test "reports schema errors in the manifest, worker and import in a single run" do
    assert {:error, problems} = load("schema")

    assert %{file: "factory.yaml", location: "#/workerDefaults/model"} in locations(problems)
    assert %{file: "workers/lead/worker.md", location: "#/workerRole"} in locations(problems)
    assert %{file: "imports/shared.yaml", location: "#/workers/include"} in locations(problems)
    assert Enum.any?(problems, &(&1.file == "workers/lead/worker.md" and &1.message =~ "extends"))
  end

  test "the check command accepts a blueprint with two workers and a gate" do
    assert {:ok, factory} = load("gated")
    assert Map.keys(factory.workers) |> Enum.sort() == ["implementer", "lead"]

    assert factory.manifest["blueprint"]["stages"]["spec"]["gates"]["signoff"]["prompt"] ==
             "Review the spec."

    assert {"Factory is valid.\n", 0} = check("gated")
  end

  test "reports a worker that has no definition" do
    assert {:error,
            [
              %{
                file: "factory.yaml",
                location: "#/blueprint/stages/build/worker",
                message: ~s(No worker named "absent" is defined.)
              }
            ]} = load("missing-worker")
  end

  test "reports a conditional edge to an undefined sibling stage" do
    assert {:error,
            [
              %{
                file: "factory.yaml",
                location: "#/blueprint/stages/build/to/0/stage",
                message: ~s(No sibling stage named "handoff" is defined.)
              }
            ]} = load("missing-stage")
  end

  test "reports a missing prompt file" do
    assert {:error,
            [
              %{
                file: "factory.yaml",
                location: "#/blueprint/stages/build/prompt/file",
                message: ~s(Prompt file "stages/build.md" does not exist.)
              }
            ]} = load("missing-prompt")
  end

  test "reports undeclared aliases in extends and direct worker references" do
    assert {:error, problems} = load("undeclared-alias")

    assert Enum.sort_by(problems, & &1.location) == [
             %{
               file: "factory.yaml",
               location: "#/blueprint/stages/build/worker",
               message: ~s(No import alias "central" is declared.)
             },
             %{
               file: "factory.yaml",
               location: "#/extends/0",
               message: ~s(No import alias "central" is declared.)
             }
           ]
  end

  test "reports an unresolved import separately from an undeclared alias" do
    assert {:error,
            [
              %{
                file: "imports/central.yml",
                location: "#/source",
                message:
                  ~s(Import "central" cannot be resolved because no local source is configured and remote fetching is off.)
              }
            ]} = load("unresolved-import")
  end

  test "the check command prints every schema and reference problem and exits nonzero" do
    assert {:error, problems} = load("combined")
    {output, status} = check("combined")
    assert status == 1

    for {file, location} <- [
          {"factory.yaml", "#/extends"},
          {"factory.yaml", "#/blueprint/start/to"},
          {"factory.yaml", "#/blueprint/stages/build/displayName"},
          {"factory.yaml", "#/blueprint/stages/build/prompt/file"},
          {"factory.yaml", "#/blueprint/stages/build/worker"},
          {"factory.yaml", "#/blueprint/stages/build/to"},
          {"factory.yaml", "#/blueprint/stages/handoff/extends"},
          {"workers/helper/worker.md", "#/extends"},
          {"imports/central.yaml", "#/source"}
        ] do
      assert %{file: file, location: location} in locations(problems)
    end

    assert String.split(output, "\n", trim: true) ==
             Enum.map(problems, &"#{&1.file}:#{&1.location}: #{&1.message}")
  end

  test "rejects all duplicate YAML mapping keys without silently choosing a value" do
    assert {:error, problems} = load("duplicate-keys")

    for {file, location} <- [
          {"factory.yaml", "#/workerDefaults/model"},
          {"factory.yaml", "#/x-extension/repeated"},
          {"workers/lead/worker.md", "#/workerRole"}
        ] do
      assert Enum.any?(
               problems,
               &(&1.file == file and &1.location == location and &1.message =~ "Duplicate")
             )
    end
  end

  test "a nested stage cannot use the foreman or route to a stage in its parent scope" do
    assert {:error, problems} = load("nested")

    assert %{file: "factory.yaml", location: "#/blueprint/stages/work/start/to"} in locations(
             problems
           )

    assert %{file: "factory.yaml", location: "#/blueprint/stages/work/stages/wrap/to"} in locations(
             problems
           )

    assert %{file: "factory.yaml", location: "#/blueprint/stages/work/stages/wrap/worker"} in locations(
             problems
           )
  end

  test "worker containment cannot form a cycle across sibling scopes" do
    folder = fresh_factory("gated")
    File.mkdir_p!(Path.join(folder, "workers/reviewer"))
    File.write!(Path.join(folder, "workers/reviewer/worker.md"), "---\n---\nReview.\n")

    File.write!(Path.join(folder, "factory.yaml"), """
    schemaVersion: "0.2.0"
    name: cyclic-containment
    repositories: [{owner: acme, name: app}]
    workerDefaults: {}
    blueprint:
      worker: lead
      start: {to: first}
      stages:
        first:
          worker: implementer
          start: {to: pair-a}
          stages:
            pair-a:
              worker: reviewer
              start: {to: action-a}
              stages:
                action-a: {worker: reviewer, prompt: Review., to: end}
              to: end
          to: second
        second:
          worker: reviewer
          start: {to: pair-b}
          stages:
            pair-b:
              worker: implementer
              start: {to: action-b}
              stages:
                action-b: {worker: implementer, prompt: Build., to: end}
              to: end
          to: end
    """)

    assert {:error, problems} = FactorySpec.load(folder)

    assert Enum.map(problems, & &1.location) == [
             "#/blueprint/stages/first/stages/pair-a/worker",
             "#/blueprint/stages/second/stages/pair-b/worker"
           ]
  end

  test "rejects a prompt file outside the factory" do
    assert {:error, [problem]} = load("invalid-path")
    assert problem.location == "#/blueprint/stages/report/prompt/file"
    assert problem.message =~ "must stay inside the factory"
  end

  test "does not follow a symlink to a prompt file or worker definition" do
    folder = fresh_factory("gated")
    prompt = Path.join(folder, "stages/spec.md")
    worker_dir = Path.join(folder, "workers/implementer")
    File.rm!(prompt)
    File.rm!(Path.join(worker_dir, "worker.md"))
    File.rmdir!(worker_dir)
    File.ln_s!(Path.join(@fixtures, "gated/stages/spec.md"), prompt)
    File.ln_s!(Path.join(@fixtures, "gated/workers/implementer"), worker_dir)

    assert {:error, problems} = FactorySpec.load(folder)

    assert Enum.any?(
             problems,
             &(&1.location == "#/blueprint/stages/spec/prompt/file" and
                 &1.message =~ "symbolic link")
           )

    assert Enum.any?(
             problems,
             &(&1.file == "workers/implementer/worker.md" and &1.message =~ "Symbolic links")
           )
  end

  test "requires worker frontmatter to be a mapping, not explicit null" do
    folder = fresh_factory("gated")
    File.write!(Path.join(folder, "workers/implementer/worker.md"), "---\nnull\n---\nPrompt\n")

    assert {:error,
            [%{file: "workers/implementer/worker.md", message: "Write exactly one YAML mapping."}]} =
             FactorySpec.load(folder)
  end

  test "requires every attached repository to name its forge in a multi-forge factory" do
    folder = fresh_factory("minimal")

    File.write!(Path.join(folder, "factory.yaml"), """
    schemaVersion: "0.2.0"
    name: multi-forge
    codeForges: [github, gitlab]
    repositories:
      - {owner: acme, name: app, codeForge: github}
      - {owner: acme, name: docs}
    workerDefaults: {}
    """)

    assert {:error, [problem]} = FactorySpec.load(folder)
    assert problem.location == "#/repositories/1/codeForge"
  end

  defp fresh_factory(name) do
    folder =
      Path.join(
        System.tmp_dir!(),
        "foreman-spec-#{System.pid()}-#{System.unique_integer([:positive])}"
      )

    File.cp_r!(Path.join(@fixtures, name), folder)
    on_exit(fn -> File.rm_rf!(folder) end)
    folder
  end

  defp check(name) do
    System.cmd("mix", ["foreman.check", Path.join(@fixtures, name)],
      stderr_to_stdout: true,
      env: [{"ERL_FLAGS", "+S 2:2"}, {"MIX_ENV", "test"}]
    )
  end

  defp locations(problems), do: Enum.map(problems, &Map.take(&1, [:file, :location]))

  defp load(name), do: FactorySpec.load(Path.join(@fixtures, name))
end
