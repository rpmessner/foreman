defmodule Foreman.RunsTest do
  use ExUnit.Case, async: true

  alias Foreman.{Connect, Runs}

  @tag :tmp_dir
  test "reopening restores the final run record, duplicate handling, outbox and hello", %{
    tmp_dir: dir
  } do
    folder = Path.join(dir, "runs")
    factory = %{manifest: %{}}

    assert {:ok, initial, []} = Runs.open(folder)
    state = Connect.new(factory, initial)
    run = "../run/one"
    offer = offer(run, "d-01")
    {state, [ack], [{:persist, first}, {:start, _}]} = Connect.step(state, offer)
    assert :ok = Runs.put(folder, first)
    {state, [progress], [{:persist, changed}]} = Connect.step(state, claim(run))
    assert changed["stage"] == []
    assert :ok = Runs.put(folder, changed)
    {_, _, [{:persist, second}, _]} = Connect.step(state, offer("run/2", "d-02"))
    assert :ok = Runs.put(folder, second)

    assert {:ok, %{^run => ^changed, "run/2" => ^second} = records, []} = Runs.open(folder)
    assert {:ok, [_, _]} = File.ls(folder)
    reopened = Connect.new(factory, records)
    assert {^reopened, [hello], []} = Connect.step(reopened, :hello)
    assert JSON.decode!(hello) == %{"type" => "hello", "version" => 2, "runs" => [run, "run/2"]}
    assert {^reopened, [^ack], []} = Connect.step(reopened, offer)
    reply = ~s({"type":"hello","version":2,"runs":[]})
    assert {%{runs: ^records}, [^progress], []} = Connect.step(reopened, reply)
  end

  @tag :tmp_dir
  test "unreadable and invalid run files are named and skipped without removing them", %{
    tmp_dir: dir
  } do
    assert {:ok, %{}, []} = Runs.open(dir)

    {_, _, [{:persist, record}, _]} =
      Connect.step(Connect.new(%{manifest: %{}}), offer("run-1", "d-1"))

    assert :ok = Runs.put(dir, record)
    bad = Path.join(dir, "bad.json")
    unreadable = Path.join(dir, "unreadable.json")
    File.write!(bad, ~s({"unexpected":true}))
    File.mkdir!(unreadable)
    File.write!(Path.join(dir, ".interrupted.tmp"), "{")

    assert {:ok, %{"run-1" => ^record}, problems} = Runs.open(dir)
    assert Enum.map(problems, & &1.file) == ["bad.json", "unreadable.json"]
    assert File.read!(bad) == ~s({"unexpected":true})
    assert File.dir?(unreadable)
  end

  @tag :tmp_dir
  test "a permanent refusal survives reopen without retrying or rolling back the run", %{
    tmp_dir: dir
  } do
    {:ok, records, []} = Runs.open(dir)
    factory = %{manifest: %{}}
    {offered, _, _} = Connect.step(Connect.new(factory, records), offer("run-1", "d-1"))
    {working, [progress], [{:persist, record}]} = Connect.step(offered, claim("run-1"))
    assert :ok = Runs.put(dir, record)

    refusal = %{
      "type" => "refusal",
      "id" => "f-1",
      "code" => "unavailable",
      "message" => "Try later."
    }

    assert {^working, [], [{:refusal, ^refusal, _}]} =
             Connect.step(working, JSON.encode!(refusal))

    assert {^working, [^progress], []} = Connect.step(working, {:retry, "f-1"})

    permanent = %{refusal | "code" => "not_allowed", "message" => "No slot."}
    sent = JSON.decode!(progress)

    assert {_, [], [{:persist, changed}, {:refusal, ^permanent, ^sent}]} =
             Connect.step(working, JSON.encode!(permanent))

    assert :ok = Runs.put(dir, changed)

    assert {:ok,
            %{
              "run-1" => %{
                "status" => "working",
                "outbox" => [],
                "refusals" => [
                  %{"code" => "not_allowed", "id" => "f-1", "type" => "progress"}
                ]
              }
            } = reopened_records, []} = Runs.open(dir)

    reopened = Connect.new(factory, reopened_records)
    assert {^reopened, [], []} = Connect.step(reopened, JSON.encode!(permanent))

    assert {%{runs: ^reopened_records}, [], []} =
             Connect.step(reopened, ~s({"type":"hello","version":2,"runs":[]}))
  end

  defp offer(run, id) do
    JSON.encode!(%{
      "type" => "start",
      "id" => id,
      "run" => run,
      "ticket" => "demo-1",
      "title" => "Research",
      "body" => "",
      "project" => "demo",
      "checkout" => "/projects/demo",
      "base_commit" => String.duplicate("1", 40)
    })
  end

  defp claim(run) do
    {:send, :foreman,
     %{"type" => "progress", "id" => "f-1", "run" => run, "stage" => [], "note" => "Starting"}}
  end
end
