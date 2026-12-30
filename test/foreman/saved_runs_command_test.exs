defmodule Foreman.SavedRunsCommandTest do
  use ExUnit.Case, async: true

  alias Foreman.{RunCommand, Runs, SavedRunsCommand}

  defmodule Herdr do
    @behaviour Foreman.Connect.RunnerCommands

    @impl true
    def run(agent, "hc", ["get", "--json", address], _cwd) do
      case Agent.get(agent, & &1[address]) do
        nil -> {:error, 3, ~s({"error":{"kind":"not_found"}})}
        "unreachable" -> {:error, 1, "Herdr unavailable"}
        state -> {:ok, JSON.encode!(%{address: address, state: state})}
      end
    end

    def run(agent, "hc", ["ls", "--json"], _cwd) do
      live = for {address, "live"} <- Agent.get(agent, & &1), do: %{"address" => address}
      child = Agent.get(agent, & &1[:unowned_child])
      {:ok, JSON.encode!(%{"terminals" => if(child, do: [child | live], else: live)})}
    end

    def run(agent, "hc", ["ls", "--json", "--label", "foreman.launch=" <> name], _cwd) do
      attempts = Agent.get(agent, &Map.get(&1, :attempts, []))
      {:ok, JSON.encode!(%{"terminals" => Enum.filter(attempts, &(&1["name"] == name))})}
    end

    def run(agent, "hc", ["kill", "--json", address], _cwd) do
      Agent.get_and_update(agent, fn states ->
        case states[address] do
          "live" -> {{:ok, ""}, Map.put(states, address, "finished")}
          _ -> {{:error, 1, "Unexpected kill"}, states}
        end
      end)
    end
  end

  @tag :tmp_dir
  test "lists saved run details and does not change the files or terminals", %{tmp_dir: folder} do
    tree = Path.join(folder, "worktree")
    File.mkdir!(tree)
    save(folder, "run-one", "waiting", workspace(tree, ~w(troot tgone)))
    save(folder, "run-two", "working", workspace(Path.join(folder, "gone"), []))
    herdr = start_supervised!({Agent, fn -> %{"troot" => "live"} end})
    before = files(folder)

    assert {:ok, [one, two]} = command(["runs"], folder, herdr)
    assert one =~ "run-one | ticket=demo-1 | state=waiting | stage=build/verify"
    assert one =~ "worktree=present"
    assert one =~ "troot (live), tgone (ended or missing)"
    assert two =~ "run-two | ticket=demo-1 | state=working | stage=build/verify"
    assert two =~ "worktree=missing"
    assert two =~ "terminals=none"
    assert files(folder) == before
    assert Agent.get(herdr, & &1["troot"]) == "live"
  end

  @tag :tmp_dir
  test "ending one run stops only its live terminals and lists what it left", %{tmp_dir: folder} do
    tree = Path.join(folder, "run worktree")
    File.mkdir!(tree)
    File.write!(Path.join(tree, "uncommitted"), "keep me")
    record = save(folder, "run-one", "waiting", workspace(tree, ["troot"]))
    :ok = Runs.put(folder, awaiting_merge(record))
    save(folder, "run-two", "working", workspace(tree, ["tother"]))
    herdr = start_supervised!({Agent, fn -> %{"troot" => "live", "tother" => "live"} end})

    assert {:ok, lines} = command(["end-run", "run-one", "Trial stopped"], folder, herdr)
    assert "Ended saved run run-one." in lines
    assert "Left worktree: #{tree}" in lines
    assert "Left branch: feat/demo-1" in lines
    assert "Left pull request: https://github.com/example/demo/pull/58" in lines
    assert Enum.any?(lines, &String.contains?(&1, "Docket was not notified"))
    assert Agent.get(herdr, & &1) == %{"troot" => "finished", "tother" => "live"}
    assert File.read!(Path.join(tree, "uncommitted")) == "keep me"
    assert {:ok, %{"run-two" => _} = remaining, []} = Runs.open(folder)
    refute Map.has_key?(remaining, "run-one")
  end

  @tag :tmp_dir
  test "refuses to kill a run terminal whose Herdr child is not owned by the run", %{
    tmp_dir: folder
  } do
    save(folder, "run-one", "working", workspace(folder, ["troot"]))
    child = %{"address" => "tother", "parent" => "troot"}
    herdr = start_supervised!({Agent, fn -> %{"troot" => "live", unowned_child: child} end})
    before = files(folder)

    assert {:error, sentence} = command(["end-run", "run-one", "Trial stopped"], folder, herdr)
    assert sentence =~ "Herdr terminal tother is a child of troot but is not part of this run."
    assert files(folder) == before
    assert Agent.get(herdr, & &1["troot"]) == "live"
  end

  @tag :tmp_dir
  test "a saved launch can clean up a terminal Herdr created before the address was saved", %{
    tmp_dir: folder
  } do
    name = "demo-1-0123456789abcdef"
    tree = Path.join(folder <> "-worktrees", name)
    record = save(folder, "run-one", "offered", workspace(tree, []))

    launch = %{
      "name" => name,
      "checkout" => folder,
      "terminal_requested" => true,
      "workspace" => %{record["workspace"] | "branch" => "feat/#{name}"}
    }

    :ok = Runs.put(folder, record |> Map.delete("workspace") |> Map.put("launch", launch))

    herdr =
      start_supervised!(
        {Agent,
         fn ->
           %{
             "treal" => "live",
             "tother" => "live",
             attempts: [
               %{"address" => "treal", "name" => name, "cwd" => tree},
               %{"address" => "tother", "name" => name, "cwd" => folder}
             ]
           }
         end}
      )

    assert {:ok, [line]} = command(["runs"], folder, herdr)
    assert line =~ "terminals=treal (live)"
    assert {:ok, _} = command(["end-run", "run-one", "Trial stopped"], folder, herdr)

    assert Agent.get(herdr, &Map.take(&1, ~w(treal tother))) == %{
             "treal" => "finished",
             "tother" => "live"
           }
  end

  @tag :tmp_dir
  test "a failed Herdr check leaves the run retryable, and missing terminals need no kill", %{
    tmp_dir: folder
  } do
    save(folder, "run-one", "working", workspace(folder, ~w(troot tgone)))
    herdr = start_supervised!({Agent, fn -> %{"troot" => "unreachable"} end})
    before = files(folder)

    assert {:error, sentence} = command(["end-run", "run-one", "Trial stopped"], folder, herdr)
    assert sentence =~ "Could not confirm whether Herdr terminal troot is live."
    assert files(folder) == before
    Agent.update(herdr, &Map.put(&1, "troot", "finished"))
    assert {:ok, _} = command(["end-run", "run-one", "Trial stopped"], folder, herdr)
  end

  @tag :tmp_dir
  test "an unknown or finished run is refused without changing anything", %{tmp_dir: folder} do
    save(folder, "run-done", "finished", workspace(folder, ["troot"]))
    before = files(folder)

    assert {:error, "No saved run named run-unknown."} =
             command(["end-run", "run-unknown", "A reason"], folder)

    assert {:error, "Saved run run-done is already finished."} =
             command(["end-run", "run-done", "A reason"], folder)

    assert files(folder) == before
  end

  @tag :tmp_dir
  test "corrupt and unreadable entries can be ended by the filename shown in the list", %{
    tmp_dir: folder
  } do
    File.write!(Path.join(folder, "bad.json"), "not json")
    File.mkdir!(Path.join(folder, "unreadable.json"))

    assert {:ok, [bad, unreadable]} = command(["runs"], folder)
    assert bad =~ "bad.json | state=unreadable"
    assert unreadable =~ "unreadable.json | state=unreadable"

    for file <- ["bad.json", "unreadable.json"] do
      assert {:ok, lines} = command(["end-run", file, "Damaged record"], folder)
      assert Enum.any?(lines, &String.contains?(&1, "Docket was not notified"))

      assert {:error, "Saved run #{file} is already finished."} ==
               command(["end-run", file, "Damaged record"], folder)
    end

    assert File.read!(Path.join(folder, "bad.json")) == "not json"
    assert File.dir?(Path.join(folder, "unreadable.json"))
    assert {:ok, %{}, []} = Runs.open(folder)
    assert {:ok, [bad, unreadable]} = command(["runs"], folder)
    assert bad =~ "bad.json | state=ended (unreadable)"
    assert unreadable =~ "unreadable.json | state=ended (unreadable)"
  end

  @tag :tmp_dir
  test "ending refuses while the runner lock is held; listing does not", %{tmp_dir: folder} do
    save(folder, "run-one", "working", workspace(folder, []))
    before = files(folder)

    assert :ok =
             RunCommand.with_lock(
               fn ->
                 assert {:error, "Stop foreman run before ending a saved run."} =
                          command(["end-run", "run-one", "A reason"], folder)

                 assert {:ok, [_]} = command(["runs"], folder)
                 assert files(folder) == before
                 :ok
               end,
               lock(folder)
             )
  end

  @tag :tmp_dir
  test "listing with no runs folder does not create one", %{tmp_dir: folder} do
    missing = Path.join(folder, "missing")
    assert {:ok, ["No saved runs."]} = command(["runs"], missing)
    refute File.exists?(missing)
  end

  defp command(args, folder, herdr \\ nil) do
    # Even tests with no terminals use the fake: unexpected commands cannot reach real Herdr.
    SavedRunsCommand.run(args, folder,
      lock_address: lock(folder),
      runner: [commands: {Herdr, herdr}]
    )
  end

  defp lock(folder),
    do: %{family: :local, path: <<0, "foreman.test.", Runs.filename(folder)::binary>>}

  defp files(folder) do
    for file <- File.ls!(folder),
        path = Path.join(folder, file),
        File.regular?(path),
        into: %{} do
      {file, File.read!(path)}
    end
  end

  defp workspace(tree, terminals) do
    %{
      "worktree" => tree,
      "branch" => "feat/demo-1",
      "base_commit" => String.duplicate("1", 40),
      "terminals" => terminals
    }
  end

  defp save(folder, id, status, workspace) do
    asks =
      if status == "waiting", do: %{"ask" => %{"kind" => "question", "commit" => nil}}, else: %{}

    record = %{
      "run" => id,
      "ticket" => "demo-1",
      "status" => status,
      "stage" => ["build", "verify"],
      "workspace" => workspace,
      "asks" => asks,
      "handled" => [],
      "outbox" => [],
      "last_outcome" => nil,
      "refusals" => []
    }

    :ok = Runs.put(folder, record)
    record
  end

  defp awaiting_merge(record) do
    pin = String.duplicate("2", 40)

    Map.merge(record, %{
      "asks" => %{"ask" => %{"kind" => "merge", "commit" => pin}},
      "execution" => %{
        "offer" => %{
          "run" => record["run"],
          "ticket" => record["ticket"],
          "title" => "Trial",
          "body" => "",
          "project" => "example/demo",
          "checkout" => record["workspace"]["worktree"]
        },
        "stack" => [
          %{"path" => [], "worker" => "lead", "state" => "active", "terminal" => "troot"}
        ],
        "notices" => []
      },
      "merge" => %{
        "phase" => "waiting",
        "id" => "merge",
        "ask" => "ask",
        "summary" => "Trial",
        "target" => %{
          "repo" => "example/demo",
          "number" => 58,
          "url" => "https://github.com/example/demo/pull/58",
          "commit" => pin
        }
      }
    })
  end
end
