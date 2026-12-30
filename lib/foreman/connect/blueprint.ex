defmodule Foreman.Connect.Blueprint do
  @moduledoc false

  # The blueprint worker owns the run, even when the initial stage names a
  # different worker. Conditional entries are for that agent to choose.
  def entry(%{manifest: %{"blueprint" => root}, workers: workers}) when is_map(root) do
    path =
      case get_in(root, ["start", "to"]) do
        stage when is_binary(stage) and stage != "end" -> [stage]
        _ -> ["start"]
      end

    worker_entry(path, workers[root["worker"]])
  end

  def entry(%{workers: %{"foreman" => worker}}), do: worker_entry(["start"], worker)

  def entry(%{workers: workers}) when map_size(workers) == 1,
    do: worker_entry(["start"], workers |> Map.values() |> hd())

  def entry(_), do: worker_entry([], nil)

  defp worker_entry(_path, nil), do: {:error, "The factory has no unambiguous first worker."}
  defp worker_entry(path, worker), do: {:ok, path, worker}

  # `end` is an exit, not a stage to report. At a nested exit, follow the
  # containing group's routes; at the root it makes a no-merge finish possible.
  # OFS reserves `start`; Docket needs a nonempty path even before the agent
  # chooses a conditional entry or when no blueprint was supplied.
  def next(factory, ["start"]), do: next(factory, [])

  def next(%{manifest: %{"blueprint" => root}}, path) when is_map(root) do
    root |> routes(path) |> Enum.uniq()
  end

  def next(_factory, []), do: [[], :end]
  def next(_factory, _path), do: []

  def root_worker(%{manifest: %{"blueprint" => %{"worker" => worker}}}), do: worker
  def root_worker(%{workers: %{"foreman" => _}}), do: "foreman"
  def root_worker(%{workers: workers}), do: workers |> Map.keys() |> hd()

  def stage(factory, path), do: scope_at(factory.manifest["blueprint"], path)

  def retry_stage(factory, [_ | _] = path) do
    {name, parent} = List.pop_at(path, -1)

    routes =
      targets(stage(factory, path)["to"])
      |> Enum.reject(&(&1 in ["end", name]))
      |> Enum.map(&(parent ++ [&1]))
      |> Enum.filter(&is_map(stage(factory, &1)))
      |> Enum.uniq()

    case routes do
      [retry] -> retry
      _ -> nil
    end
  end

  def retry_stage(_factory, _path), do: nil

  # For a managed terminal, only expand inline groups. A foreign group is an
  # atomic stage to its caller; only its child terminal can see its entry routes.
  def scoped_next(factory, boundary, worker, current, returned?) do
    root = factory.manifest["blueprint"]
    current = if current == ["start"], do: [], else: current
    node = scope_at(root, current)

    cond do
      is_nil(root) ->
        next(factory, current)

      not returned? and is_map(node["start"]) ->
        scoped_targets(root, boundary, worker, current, targets(node["start"]["to"]))

      current == boundary ->
        [:end]

      true ->
        scoped_exit(root, boundary, worker, current)
    end
    |> Enum.uniq()
  end

  defp scoped_exit(root, boundary, worker, path) do
    {_, parent} = List.pop_at(path, -1)
    scoped_targets(root, boundary, worker, parent, targets(scope_at(root, path)["to"]))
  end

  defp scoped_targets(root, boundary, worker, parent, targets) do
    Enum.flat_map(targets, fn
      "end" when parent == boundary ->
        [:end]

      "end" ->
        scoped_exit(root, boundary, worker, parent)

      name ->
        path = parent ++ [name]

        case scope_at(root, path) do
          %{"worker" => ^worker, "start" => %{"to" => to}} ->
            [path | scoped_targets(root, boundary, worker, path, targets(to))]

          %{} ->
            [path]

          _ ->
            []
        end
    end)
  end

  defp routes(root, []), do: expand(root, root, [], targets(get_in(root, ["start", "to"])))

  defp routes(root, path) do
    {name, parent} = List.pop_at(path, -1)

    case scope_at(root, parent) do
      %{"stages" => %{^name => %{"start" => %{"to" => to}} = stage}} ->
        expand(root, stage, path, targets(to))

      %{"stages" => %{^name => stage}} ->
        expand(root, scope_at(root, parent), parent, targets(stage["to"]))

      _ ->
        []
    end
  end

  defp expand(root, scope, parent, targets) do
    Enum.flat_map(targets, fn
      "end" when parent == [] ->
        [:end]

      "end" ->
        {name, outer_path} = List.pop_at(parent, -1)
        outer = scope_at(root, outer_path)
        expand(root, outer, outer_path, targets(get_in(outer, ["stages", name, "to"])))

      name ->
        path = parent ++ [name]

        case get_in(scope, ["stages", name]) do
          %{"start" => %{"to" => to}} = child -> [path | expand(root, child, path, targets(to))]
          %{} -> [path]
          _ -> []
        end
    end)
  end

  defp scope_at(root, []), do: root
  defp scope_at(root, path), do: get_in(root, Enum.flat_map(path, &["stages", &1]))

  defp targets(name) when is_binary(name), do: [name]
  defp targets(branches) when is_list(branches), do: Enum.map(branches, & &1["stage"])
  defp targets(_), do: []
end
