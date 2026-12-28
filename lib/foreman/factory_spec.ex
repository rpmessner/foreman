defmodule Foreman.FactorySpec do
  @moduledoc "Reads an Open Factory Spec 0.2.0 folder without executing it."

  alias Foreman.FactorySpec.{References, Schemas}

  @doc "Loads the manifest and workers, or returns problems with relative files and JSON Pointer locations."
  def load(folder) do
    root = Path.expand(folder)
    schemas = Schemas.build()
    {manifest, manifest_problems} = document(root, "factory.yaml", :yaml, schemas.factory)
    {workers, worker_problems} = workers(root, schemas.worker)
    {imports, import_problems} = imports(root, schemas.import)
    references = References.problems(manifest, workers, imports, &local_path(root, &1, :regular))

    case manifest_problems ++ worker_problems ++ import_problems ++ references do
      [] -> {:ok, %{manifest: manifest, workers: Map.new(workers, &{&1.name, &1.data})}}
      problems -> {:error, Enum.sort_by(Enum.uniq(problems), &{&1.file, &1.location, &1.message})}
    end
  end

  defp imports(root, schema) do
    {names, problems} = directory(root, "imports")

    names
    |> Enum.filter(&(Path.extname(&1) in [".yaml", ".yml"]))
    |> Enum.map_reduce(problems, fn name, problems ->
      file = "imports/#{name}"
      {data, more} = document(root, file, :yaml, schema)

      {%{alias: Path.rootname(name), file: file, data: data, valid?: more == []},
       problems ++ more}
    end)
  end

  defp workers(root, schema) do
    {names, problems} = directory(root, "workers")

    Enum.reduce(names, {[], problems}, fn
      "@" <> _ = alias_dir, {workers, problems} ->
        {names, more} = directory(root, "workers/#{alias_dir}")

        Enum.reduce(names, {workers, more ++ problems}, fn name, acc ->
          read_worker(root, "#{alias_dir}/#{name}", schema, acc)
        end)

      name, acc ->
        read_worker(root, name, schema, acc)
    end)
  end

  defp read_worker(root, name, schema, {workers, problems}) do
    file = "workers/#{name}/worker.md"

    case local_path(root, file, :regular) do
      {:error, reason} when reason in [:enoent, :enotdir] ->
        {workers, problems}

      _ ->
        {data, more} = document(root, file, :markdown, schema)
        {[%{name: name, file: file, data: data} | workers], more ++ problems}
    end
  end

  defp directory(root, relative) do
    with {:ok, path} <- local_path(root, relative, :directory),
         {:ok, entries} <- File.ls(path) do
      {valid, invalid} = Enum.split_with(entries, &String.valid?/1)

      problems =
        Enum.map(invalid, &problem(relative, [], "Directory entry #{inspect(&1)} is not UTF-8."))

      {Enum.sort(valid), problems}
    else
      {:error, :enoent} -> {[], []}
      {:error, reason} -> {[], [problem(relative, [], file_error(reason))]}
    end
  end

  defp document(root, file, format, schema) do
    with {:ok, path} <- local_path(root, file, :regular),
         {:ok, text} <- File.read(path),
         {:ok, data} <- parse_document(text, format) do
      fields = if format == :markdown, do: data.frontmatter, else: data
      {data, Schemas.problems(schema, fields, file)}
    else
      {:error, reason} when is_atom(reason) ->
        {nil, [problem(file, [], file_error(reason))]}

      {:error, issues} when is_list(issues) ->
        {nil, Enum.map(issues, fn {path, message} -> problem(file, path, message) end)}

      {:error, message} ->
        {nil, [problem(file, [], message)]}
    end
  end

  defp parse_document(text, format) do
    if String.valid?(text) do
      text = String.replace(text, ["\r\n", "\r"], "\n")
      parse_text(text, format)
    else
      {:error, "Use UTF-8 text."}
    end
  end

  defp parse_text(text, :yaml), do: parse_yaml(text)

  defp parse_text(text, :markdown) do
    case String.split(text, "\n") do
      ["---" | lines] ->
        case Enum.split_while(lines, &(&1 != "---")) do
          {frontmatter, ["---" | body]} ->
            with {:ok, fields} <- parse_yaml(Enum.join(frontmatter, "\n"), true) do
              {:ok, %{frontmatter: fields, prompt: Enum.join(body, "\n")}}
            end

          _ ->
            {:error, "Close the YAML frontmatter with a --- line."}
        end

      _ ->
        {:error, "Start the file with a --- YAML frontmatter line."}
    end
  end

  defp parse_yaml(text, empty? \\ false) do
    # The keyword view preserves duplicate entries; the normal view distinguishes {} from [].
    with {:ok, [entries]} <- YamlElixir.read_all_from_string(text, maps_as_keywords: true),
         [] <- yaml_key_problems(entries, []),
         {:ok, [map]} when is_map(map) <- YamlElixir.read_all_from_string(text),
         true <- map_size(map) > 0 or explicit_mapping?(text) do
      {:ok, map}
    else
      {:ok, []} when empty? ->
        {:ok, %{}}

      {:error, %YamlElixir.ParsingError{} = error} ->
        location = if error.line, do: " at line #{error.line}, column #{error.column}", else: ""
        {:error, "Invalid YAML#{location}: #{error.message}."}

      [_ | _] = problems ->
        {:error, problems}

      _ ->
        {:error, "Write exactly one YAML mapping."}
    end
  end

  # YamlElixir converts a top-level null to an empty map; consult the parser
  # tag for the empty-map case so that an explicit null is not accepted.
  defp explicit_mapping?(text) do
    match?(
      [{:yamerl_doc, {:yamerl_map, _, _, _, _}}],
      :yamerl_constr.string(text, detailed_constr: true)
    )
  end

  defp yaml_key_problems(entries, path) when is_list(entries) do
    case entries do
      [{_, _} | _] ->
        key_problems =
          entries
          |> Enum.frequencies_by(&elem(&1, 0))
          |> Enum.flat_map(fn
            {key, _} when not is_binary(key) ->
              [{path, "YAML mapping keys must be strings."}]

            {key, count} when count > 1 ->
              [{path ++ [key], "Duplicate YAML mapping key #{inspect(key)}."}]

            _ ->
              []
          end)

        children =
          for {key, value} <- entries,
              is_binary(key),
              problem <- yaml_key_problems(value, path ++ [key]),
              do: problem

        key_problems ++ children

      _ ->
        entries
        |> Enum.with_index()
        |> Enum.flat_map(fn {value, index} -> yaml_key_problems(value, path ++ [index]) end)
    end
  end

  defp yaml_key_problems(_scalar, _path), do: []

  defp local_path(root, relative, type) do
    parts = Path.split(relative)

    if Path.type(relative) == :relative and parts != [] do
      walk_path([root], Enum.reject(parts, &(&1 == ".")), type)
    else
      {:error, :outside_root}
    end
  end

  defp walk_path([path | _], [], :directory), do: {:ok, path}
  defp walk_path(_parents, [], _type), do: {:error, :enotdir}
  defp walk_path([_root], [".." | _], _type), do: {:error, :outside_root}
  defp walk_path([_current | parents], [".." | rest], type), do: walk_path(parents, rest, type)

  defp walk_path([parent | _] = parents, [name | rest], type) do
    path = Path.join(parent, name)
    expected = if rest == [], do: type, else: :directory

    case File.lstat(path) do
      {:ok, %{type: :symlink}} -> {:error, :symlink}
      {:ok, %{type: ^expected}} when rest == [] -> {:ok, path}
      {:ok, %{type: ^expected}} -> walk_path([path | parents], rest, type)
      {:ok, _} -> {:error, :enotdir}
      {:error, reason} -> {:error, reason}
    end
  end

  defp file_error(:symlink), do: "Symbolic links are not followed inside a factory."
  defp file_error(:outside_root), do: "Use a relative path inside the factory."
  defp file_error(reason), do: "Cannot read this path: #{:file.format_error(reason)}."

  defp problem(file, path, message) do
    location =
      "#" <> Enum.map_join(path, "", &("/" <> JSV.Ref.escape_json_pointer(to_string(&1))))

    %{file: file, location: location, message: message}
  end
end
