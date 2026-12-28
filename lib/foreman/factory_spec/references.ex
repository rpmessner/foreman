defmodule Foreman.FactorySpec.References do
  @moduledoc false

  def problems(manifest, workers, imports, path_status) do
    manifest = mapping(manifest)
    blueprint = manifest["blueprint"]

    context = %{
      aliases: MapSet.new(imports, & &1.alias),
      workers: Map.new(workers, &{&1.name, &1.data}),
      path_status: path_status,
      repositories: forges_for_repositories(manifest),
      multiple_forges?: length(list(manifest["codeForges"])) > 1,
      blueprint?: is_map(blueprint),
      root_worker: mapping(blueprint)["worker"],
      # The effective roles cannot be counted when a worker or shared source failed to load.
      roles_known?:
        imports == [] and not Map.has_key?(manifest, "extends") and
          Enum.all?(
            workers,
            &match?(
              %{frontmatter: frontmatter} when not is_map_key(frontmatter, "extends"),
              &1.data
            )
          )
    }

    {_, blueprint_problems} = blueprint_scope(blueprint, ["blueprint"], MapSet.new(), context)

    factory_extends(manifest["extends"], context) ++
      repository_forge_problems(manifest, context) ++
      settings(manifest, "factory.yaml", [], context) ++
      Enum.flat_map(~w(workerDefaults agentDefaults scorerDefaults), fn key ->
        settings(manifest[key], "factory.yaml", [key], context)
      end) ++
      blueprint_problems ++
      containment_problems(blueprint) ++
      foreman_count(blueprint, context) ++
      Enum.flat_map(workers, &worker_problems(&1, context)) ++
      import_problems(imports, context)
  end

  defp factory_extends(extends, context) when is_list(extends) do
    extends
    |> Enum.with_index()
    |> Enum.flat_map(fn {ref, index} ->
      shared(ref, "factory.yaml", ["extends", index], context)
    end)
  end

  defp factory_extends(extends, context),
    do: shared(extends, "factory.yaml", ["extends"], context)

  defp foreman_count(blueprint, %{roles_known?: true, workers: workers}) do
    foremen = for {name, %{frontmatter: %{"workerRole" => "foreman"}}} <- workers, do: name

    case foremen do
      [foreman] ->
        case blueprint do
          %{"worker" => worker} when is_map_key(workers, worker) and worker != foreman ->
            issue(
              "factory.yaml",
              ["blueprint", "worker"],
              "The root worker must be the foreman (#{inspect(foreman)})."
            )

          _ ->
            []
        end

      _ ->
        issue(
          "factory.yaml",
          [],
          "Define exactly one worker with workerRole: foreman (found #{length(foremen)})."
        )
    end
  end

  defp foreman_count(_blueprint, _context), do: []

  defp worker_problems(%{name: name, file: file, data: data}, context) do
    frontmatter = if data, do: data.frontmatter, else: %{}

    override =
      case String.split(name, "/", parts: 2) do
        ["@" <> alias_name, _name] -> declared_alias(alias_name, file, [], context)
        _ -> []
      end

    spawnable =
      cond do
        not Map.has_key?(frontmatter, "spawnableBy") ->
          []

        context.blueprint? ->
          issue(
            file,
            ["spawnableBy"],
            "Do not declare spawnableBy in a factory with a blueprint."
          )

        true ->
          frontmatter["spawnableBy"]
          |> list()
          |> Enum.with_index()
          |> Enum.flat_map(fn {ref, index} ->
            worker_ref(ref, file, ["spawnableBy", index], context)
          end)
      end

    override ++
      spawnable ++
      shared(frontmatter["extends"], file, ["extends"], context) ++
      settings(frontmatter, file, [], context)
  end

  defp import_problems(imports, context) do
    duplicates = Enum.frequencies_by(imports, & &1.alias)

    Enum.flat_map(imports, fn %{alias: name, file: file, valid?: valid?, data: data} ->
      alias_problems =
        cond do
          name in ["warp", "team"] ->
            issue(file, [], "Import alias #{inspect(name)} is reserved.")

          name == "" or Regex.match?(~r/\s/u, name) ->
            issue(file, [], "Give the import file a nonempty alias without spaces.")

          duplicates[name] > 1 ->
            issue(file, [], "Import alias #{inspect(name)} is declared more than once.")

          true ->
            []
        end

      source_problems =
        if valid? do
          forge_hint =
            if context.multiple_forges? and not explicit_forge?(data["source"]) do
              issue(
                file,
                ["source"],
                "Name the import's code forge when the factory declares more than one."
              )
            else
              []
            end

          forge_hint ++
            issue(
              file,
              ["source"],
              "Import #{inspect(name)} cannot be resolved because no local source is configured and remote fetching is off."
            )
        else
          []
        end

      alias_problems ++ source_problems
    end)
  end

  defp explicit_forge?(source) when is_binary(source),
    do: Regex.match?(~r/^\s*[^\s:@\/]+\s*:/u, source)

  defp explicit_forge?(source), do: is_binary(source["codeForge"])

  defp blueprint_scope(scope, path, seen, context) when is_map(scope) do
    stages = mapping(scope["stages"])
    start = edges(mapping(scope["start"])["to"], path ++ ["start", "to"])

    routes =
      Map.new(stages, fn {name, stage} ->
        {name, edges(mapping(stage)["to"], path ++ ["stages", name, "to"])}
      end)

    missing =
      check_edges(start, stages, false) ++
        Enum.flat_map(routes, fn {_, edges} -> check_edges(edges, stages, true) end)

    cannot_end =
      if missing == [] and start != [] and
           not reachable?(
             "end",
             edge_targets(start),
             Map.new(routes, fn {stage, exits} -> {stage, edge_targets(exits)} end),
             MapSet.new()
           ) do
        issue(
          "factory.yaml",
          path ++ ["start", "to"],
          "No path from start reaches end in this scope."
        )
      else
        []
      end

    own = blueprint_refs(scope, path, context) ++ missing ++ cannot_end

    {nested, seen} =
      Enum.map_reduce(Enum.sort(stages), seen, fn {name, stage}, seen ->
        stage_path = path ++ ["stages", name]

        duplicate =
          if MapSet.member?(seen, name),
            do:
              issue(
                "factory.yaml",
                stage_path,
                "Stage #{inspect(name)} must have a globally unique name."
              ),
            else: []

        seen = MapSet.put(seen, name)
        stage = mapping(stage)

        prompt =
          prompt_ref(mapping(stage["prompt"])["file"], stage_path ++ ["prompt", "file"], context)

        foreman =
          if (path != ["blueprint"] or is_map(stage["stages"])) and
               is_binary(context.root_worker) and stage["worker"] == context.root_worker do
            issue(
              "factory.yaml",
              stage_path ++ ["worker"],
              "Do not staff the root worker inside a nested scope."
            )
          else
            []
          end

        {seen, problems} =
          if is_map(stage["stages"]) do
            blueprint_scope(stage, stage_path, seen, context)
          else
            {seen, blueprint_refs(stage, stage_path, context)}
          end

        {duplicate ++ prompt ++ foreman ++ problems, seen}
      end)

    {seen, own ++ Enum.concat(nested)}
  end

  defp blueprint_scope(_scope, _path, seen, _context), do: {seen, []}

  defp containment_problems(blueprint) do
    links = containment_links(blueprint, ["blueprint"])
    graph = Enum.group_by(links, &elem(&1, 0), &elem(&1, 1))

    Enum.flat_map(links, fn {parent, child, path} ->
      if reachable?(parent, [child], graph, MapSet.new()) do
        issue(
          "factory.yaml",
          path,
          "Scope worker #{inspect(child)} forms a containment cycle with #{inspect(parent)}."
        )
      else
        []
      end
    end)
  end

  defp containment_links(%{"stages" => stages} = scope, path) when is_map(stages) do
    Enum.flat_map(stages, fn
      {name, %{"stages" => nested} = stage} when is_map(nested) ->
        child_path = path ++ ["stages", name]
        descendants = containment_links(stage, child_path)

        case {scope["worker"], stage["worker"]} do
          {parent, child} when is_binary(parent) and is_binary(child) ->
            [{parent, child, child_path ++ ["worker"]} | descendants]

          _ ->
            descendants
        end

      _ ->
        []
    end)
  end

  defp containment_links(_scope, _path), do: []

  defp blueprint_refs(node, path, context) do
    file = "factory.yaml"

    shared(node["extends"], file, path ++ ["extends"], context) ++
      worker_ref(node["worker"], file, path ++ ["worker"], context) ++
      Enum.flat_map(mapping(node["staffing"]), fn {stage, worker} ->
        worker_ref(worker, file, path ++ ["staffing", stage], context)
      end) ++
      Enum.flat_map(mapping(node["workers"]), fn {base, replacement} ->
        location = path ++ ["workers", base]
        # The key identifies a worker in the imported graph, not a local worker.
        worker_ref(replacement, file, location, context)
      end)
  end

  defp edges(target, path) when is_binary(target), do: [{target, path}]

  defp edges(conditions, path) when is_list(conditions) do
    for {%{"stage" => target}, index} <- Enum.with_index(conditions),
        is_binary(target),
        do: {target, path ++ [index, "stage"]}
  end

  defp edges(_other, _path), do: []

  defp check_edges(edges, stages, end_allowed?) do
    Enum.flat_map(edges, fn
      {"end", _} when end_allowed? ->
        []

      {"end", path} ->
        issue("factory.yaml", path, "Start must target a sibling stage, not end.")

      {target, _} when is_map_key(stages, target) ->
        []

      {target, path} ->
        issue("factory.yaml", path, "No sibling stage named #{inspect(target)} is defined.")
    end)
  end

  defp edge_targets(edges), do: Enum.map(edges, &elem(&1, 0))

  defp reachable?(_target, [], _graph, _seen), do: false
  defp reachable?(target, [target | _], _graph, _seen), do: true

  defp reachable?(target, [node | rest], graph, seen) do
    if MapSet.member?(seen, node) do
      reachable?(target, rest, graph, seen)
    else
      reachable?(target, Map.get(graph, node, []) ++ rest, graph, MapSet.put(seen, node))
    end
  end

  defp prompt_ref(file, path, context) when is_binary(file) do
    case context.path_status.(file) do
      {:ok, _} ->
        []

      {:error, :outside_root} ->
        issue("factory.yaml", path, "Prompt path #{inspect(file)} must stay inside the factory.")

      {:error, :symlink} ->
        issue("factory.yaml", path, "Prompt path #{inspect(file)} uses a symbolic link.")

      {:error, :enoent} ->
        issue("factory.yaml", path, "Prompt file #{inspect(file)} does not exist.")

      {:error, _} ->
        issue(
          "factory.yaml",
          path,
          "Prompt path #{inspect(file)} is not an accessible regular file."
        )
    end
  end

  defp prompt_ref(_other, _path, _context), do: []

  defp worker_ref(ref, file, path, context) when is_binary(ref) do
    if String.contains?(ref, "/") do
      shared(ref, file, path, context)
    else
      if Map.has_key?(context.workers, ref),
        do: [],
        else: issue(file, path, "No worker named #{inspect(ref)} is defined.")
    end
  end

  defp worker_ref(_other, _file, _path, _context), do: []

  defp shared("warp/" <> _ = ref, file, path, _context),
    do:
      issue(
        file,
        path,
        "Warp-hosted reference #{inspect(ref)} cannot be resolved because remote fetching is off."
      )

  defp shared(%{"source" => _, "name" => _}, file, path, _context),
    do:
      issue(
        file,
        path,
        "This shared-source reference cannot be resolved because no local source is configured and remote fetching is off."
      )

  defp shared(ref, file, path, context) when is_binary(ref) do
    case String.split(ref, "/", parts: 2) do
      [alias_name, _] -> declared_alias(alias_name, file, path, context)
      _ -> []
    end
  end

  defp shared(_other, _file, _path, _context), do: []

  defp declared_alias(name, file, path, context) do
    if MapSet.member?(context.aliases, name),
      do: [],
      else: issue(file, path, "No import alias #{inspect(name)} is declared.")
  end

  defp settings(fields, file, path, context) when is_map(fields) do
    router =
      case fields["model"] do
        "router:" <> ref -> shared(ref, file, path ++ ["model"], context)
        _ -> []
      end

    repos = repo_refs(list(fields["requiredRepos"]), file, path ++ ["requiredRepos"], context)

    hooks =
      fields["hooks"]
      |> list()
      |> Enum.with_index()
      |> Enum.flat_map(fn {hook, index} ->
        repo_ref(
          mapping(hook)["repository"],
          file,
          path ++ ["hooks", index, "repository"],
          context
        )
      end)

    router ++ repos ++ hooks ++ runner_ref(fields["runner"], file, path ++ ["runner"], context)
  end

  defp settings(_fields, _file, _path, _context), do: []

  defp runner_ref(ref, file, path, context) when is_binary(ref) do
    cond do
      String.contains?(ref, "/") ->
        shared(ref, file, path, context)

      ref in ["", ".", ".."] or String.contains?(ref, ["\\", <<0>>]) ->
        issue(file, path, "Use a runner name or a shared runner reference.")

      match?({:ok, _}, context.path_status.("runners/#{ref}.yaml")) ->
        []

      true ->
        issue(file, path, "No local runner file exists for #{inspect(ref)}.")
    end
  end

  defp runner_ref(_other, _file, _path, _context), do: []

  defp repository_forge_problems(manifest, %{multiple_forges?: true}) do
    for {repo, index} <- Enum.with_index(list(manifest["repositories"])),
        is_map(repo) and not Map.has_key?(repo, "codeForge"),
        problem <-
          issue(
            "factory.yaml",
            ["repositories", index, "codeForge"],
            "Name the repository's code forge when the factory declares more than one."
          ),
        do: problem
  end

  defp repository_forge_problems(_manifest, _context), do: []

  defp forges_for_repositories(manifest) do
    default =
      case manifest["codeForges"] do
        [forge] -> forge
        _ -> nil
      end

    for %{"owner" => owner, "name" => name} = repo <- list(manifest["repositories"]),
        reduce: %{} do
      acc ->
        Map.update(
          acc,
          {owner, name},
          MapSet.new([repo["codeForge"] || default]),
          &MapSet.put(&1, repo["codeForge"] || default)
        )
    end
  end

  defp repo_refs(repos, file, path, context) do
    repos
    |> Enum.with_index()
    |> Enum.flat_map(fn {repo, index} -> repo_ref(repo, file, path ++ [index], context) end)
  end

  defp repo_ref(%{"owner" => owner, "name" => name} = repo, file, path, context)
       when is_binary(owner) and is_binary(name) do
    forges = Map.get(context.repositories, {owner, name}, MapSet.new())
    forge = repo["codeForge"]
    label = inspect("#{owner}/#{name}")

    cond do
      is_nil(forge) and MapSet.size(forges) > 1 ->
        issue(file, path, "Name the code forge to disambiguate repository #{label}.")

      is_nil(forge) and MapSet.size(forges) == 1 ->
        []

      MapSet.member?(forges, forge) ->
        []

      true ->
        issue(file, path, "No attached repository matches #{label} on the specified forge.")
    end
  end

  defp repo_ref(_repo, _file, _path, _context), do: []

  defp mapping(value) when is_map(value), do: value
  defp mapping(_value), do: %{}

  defp list(value) when is_list(value), do: value
  defp list(_value), do: []

  defp issue(file, path, message) do
    location =
      "#" <> Enum.map_join(path, "", &("/" <> JSV.Ref.escape_json_pointer(to_string(&1))))

    [%{file: file, location: location, message: message}]
  end
end
