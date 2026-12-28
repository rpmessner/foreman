defmodule Foreman.FactorySpec.Schemas do
  @moduledoc false
  @behaviour JSV.Resolver

  # Give the vendored files a common base URI for relative $refs. The resolver
  # only serves these four files; their bytes on disk are unchanged.
  @base "https://open-factory-spec.invalid/0.2.0/"
  @files ~w(factory worker import common)

  def build do
    directory = Application.app_dir(:foreman, "priv/open_factory_spec/0.2.0")

    schemas =
      Map.new(@files, fn name ->
        file = name <> ".schema.json"
        {@base <> file, directory |> Path.join(file) |> File.read!() |> JSON.decode!()}
      end)

    Map.new([:factory, :worker, :import], fn kind ->
      {kind,
       JSV.build!(%{"$ref" => "#{@base}#{kind}.schema.json"}, resolver: {__MODULE__, schemas})}
    end)
  end

  @impl true
  def resolve(uri, schemas) do
    case Map.fetch(schemas, uri) do
      {:ok, schema} -> {:normal, schema}
      :error -> {:error, {:unknown_schema, uri}}
    end
  end

  def problems(root, data, file) do
    case JSV.validate(data, root, cast: false) do
      {:ok, _} ->
        []

      {:error, error} ->
        error
        |> JSV.normalize_error(min_error_level: JSV.ErrorFormatter.level_cause())
        |> Map.fetch!(:details)
        |> issues(file)
    end
  end

  defp issues(details, file) do
    Enum.flat_map(details, fn %{instanceLocation: location, errors: errors} ->
      Enum.flat_map(errors, fn
        %{details: [_ | _] = nested} ->
          issues(nested, file)

        %{message: message} ->
          first = String.first(message)
          sentence = String.capitalize(first) <> String.replace_prefix(message, first, "")
          [%{file: file, location: location, message: String.trim_trailing(sentence, ".") <> "."}]
      end)
    end)
  end
end
