defmodule Foreman.Runner.RepoFacts do
  @moduledoc false
  alias Foreman.Runner.Commands

  def read(opts, path) do
    with {:ok, %{} = routes} <- Commands.docket(opts, path, ["coordinator", "--json"]),
         {:ok, route} <- route(routes[path]) do
      case mode(opts, path) do
        {:ok, mode} -> Map.merge(route, %{mode: mode, watch_confirmed?: true})
        _ -> Map.merge(route, %{mode: :watch, watch_confirmed?: false})
      end
    else
      _ -> %{mode: :watch, parked: false, coordinator: true, watch_confirmed?: false}
    end
  end

  def queue(opts, path) do
    with {:ok, ready} when is_list(ready) <-
           Commands.docket(opts, path, ["ready", "--go", "--json"]),
         {:ok, %{} = capacity} <- Commands.docket(opts, path, ["capacity", "--json"]) do
      {ready, capacity}
    else
      _ -> {[], %{}}
    end
  end

  def needs_review(opts, repo) do
    case Commands.docket(opts, repo, ["repo", "review-routing", "--json"]) do
      {:ok, %{"needs_review" => required}} when is_boolean(required) -> required
      _ -> nil
    end
  end

  def watch_observations(opts, repo) do
    with {:ok, tickets} <- tickets(opts, repo) do
      {:ok, %{tickets: tickets, holds: %{}, questions: %{}}}
    end
  end

  def observations(opts, repo) do
    with {:ok, %{"pending_instructions" => pending}} when is_list(pending) <-
           Commands.go_state(opts, repo),
         {:ok, %{} = holds} <- holds(opts, repo),
         {:ok, tickets} <- tickets(opts, repo),
         {:ok, questions} when is_list(questions) <-
           Commands.docket(opts, repo, ["question", "ls", "--json"]) do
      {:ok,
       %{
         instructions: instructions(pending),
         holds: holds,
         tickets: tickets,
         questions: Enum.group_by(Enum.filter(questions, &is_map/1), & &1["ticket"])
       }}
    else
      _ -> {:error, :repo_observations}
    end
  end

  def held?(opts, repo, ticket) do
    ticket_hold(opts, repo, ticket) != {:ok, nil}
  end

  def ticket_hold(opts, repo, ticket) do
    case holds(opts, repo) do
      {:ok, %{} = holds} -> {:ok, owner_hold(holds[ticket])}
      _ -> {:error, :holds_unavailable}
    end
  end

  def owner_hold(nil), do: nil
  def owner_hold(%{"hold" => %{} = hold}), do: owner_hold(hold)
  # Docket records a PR wait through the same store as owner holds. It is
  # not a repo/ticket veto: the pinned approval guard owns that wait.
  def owner_hold(%{"waits_on" => "https://github.com/" <> _}), do: nil
  def owner_hold(%{"reason" => reason} = hold) when is_binary(reason), do: hold
  def owner_hold(_), do: %{"reason" => "unrecognised docket hold"}

  defp instructions(rows) when is_list(rows) do
    rows
    |> Enum.filter(fn
      %{"id" => id, "ticket" => ticket, "kind" => kind}
      when is_binary(id) and kind in ["stop", "ordinary"] ->
        Foreman.Runner.Records.ticket?(ticket) and Regex.match?(~r/\A[0-9a-f]{12}\z/, id)

      _ ->
        false
    end)
    |> Enum.group_by(& &1["ticket"])
  end

  defp instructions(_), do: %{}

  defp tickets(opts, repo) do
    case Commands.docket(opts, repo, ["ls", "--json"]) do
      {:ok, rows} when is_list(rows) ->
        {:ok, Map.new(for %{"id" => id} = row <- rows, do: {id, row})}

      _ ->
        {:error, :tickets_unavailable}
    end
  end

  defp holds(opts, repo), do: Commands.docket(opts, repo, ["hold", "--list", "--json"])

  def select_data(ticket, {ready, capacity}) do
    row = Enum.find(ready, &match?(%{"id" => ^ticket, "status" => "open"}, &1)) || %{}

    go = is_map(row["go"]) or is_binary(row["go_from"])

    slot_free =
      case {row["pickup"], capacity} do
        {pickup, %{"granted" => grants}}
        when pickup in ["granted", "needs_design"] and is_list(grants) ->
          Enum.any?(grants, fn
            %{"ticket" => ^ticket, "job" => "design_round"} -> true
            %{"ticket" => ^ticket, "job" => "new"} -> pickup == "granted"
            _ -> false
          end)

        {"needs_design", %{"status" => "available", "remaining" => remaining} = report}
        when is_integer(remaining) and remaining > 0 ->
          not Map.has_key?(report, "granted")

        {"unclaimed",
         %{"total" => nil, "limit" => nil, "status" => "global limit unset"} = report} ->
          case report do
            %{"repo_limit" => nil} ->
              true

            %{"repo_limit" => limit, "repo_running" => running}
            when is_integer(limit) and is_integer(running) and running >= 0 ->
              running < limit

            _ ->
              false
          end

        _ ->
          false
      end

    %{
      go: go,
      unclaimed:
        (row["pickup"] in ["granted", "unclaimed"] or design_can_start?(row)) and
          row["pulls_checked"] == true,
      slot_free: slot_free
    }
  end

  def design_can_start?(row),
    do:
      row["pickup"] == "needs_design" and row["why"] in ["missing", "incomplete", "not_approved"]

  defp route(%{"source" => "parked"}), do: {:ok, %{parked: true, coordinator: false}}

  defp route(%{"source" => "covered"} = route),
    do: {:ok, %{parked: false, coordinator: Map.has_key?(route, "warning")}}

  defp route(%{"source" => "unreachable", "reason" => "No coordinator is running"}),
    do: route(%{"source" => "covered"})

  defp route(%{"source" => _}), do: {:ok, %{parked: false, coordinator: true}}
  defp route(_), do: {:error, :missing_route}

  defp mode(opts, repo) do
    path = Path.join([repo, ".factory", "imports", "house.yaml"])

    case File.lstat(path) do
      {:error, :enoent} ->
        {:ok, :watch}

      {:ok, %{type: :regular}} ->
        case Commands.yaml(opts, repo, path, "parse_yaml_mapping") do
          {:ok, %{"x-house" => %{"runner" => "drive"}}} -> {:ok, :drive}
          {:ok, %{} = _data} -> {:ok, :watch}
          error -> {:error, error}
        end

      error ->
        {:error, error}
    end
  end
end
