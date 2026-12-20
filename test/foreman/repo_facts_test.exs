defmodule Foreman.Runner.RepoFactsTest do
  use ExUnit.Case, async: true
  alias Foreman.Runner.RepoFacts

  test "an unranked docket queue still respects the repo's own build limit" do
    ready = [
      %{
        "id" => "demo-1",
        "pickup" => "unclaimed",
        "status" => "open",
        "go_from" => "demo",
        "pulls_checked" => true
      }
    ]

    capacity = %{
      "limit" => nil,
      "total" => nil,
      "repo_limit" => 1,
      "repo_running" => 0,
      "status" => "global limit unset"
    }

    assert %{slot_free: true} = RepoFacts.select_data("demo-1", {ready, capacity})

    assert %{slot_free: false} =
             RepoFacts.select_data("demo-1", {ready, %{capacity | "repo_running" => 1}})

    assert %{slot_free: false} =
             RepoFacts.select_data("demo-1", {ready, %{capacity | "repo_running" => nil}})
  end
end
