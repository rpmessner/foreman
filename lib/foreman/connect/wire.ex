defmodule Foreman.Connect.Wire do
  @moduledoc false

  @schema_file Path.expand("../../../priv/docket_connect/connect.schema.json", __DIR__)
  @external_resource @schema_file
  @schema @schema_file |> File.read!() |> JSON.decode!()
  @version @schema["properties"]["version"]["const"]

  def version, do: @version

  def build do
    Map.new([docket: "from_docket", foreman: "from_foreman"], fn {direction, property} ->
      selected = Map.take(@schema, ["$schema", "$defs"])
      {direction, JSV.build!(Map.merge(selected, @schema["properties"][property]))}
    end)
  end

  def decode(line, schemas) do
    with true <- String.valid?(line),
         {:ok, frame} <- JSON.decode(line) do
      check_docket(frame, schemas.docket)
    else
      _ -> {:invalid, "unparseable", nil}
    end
  end

  # A different wire version need not use this version's hello payload.
  # The version must still deserialize as a Rust u32.
  defp check_docket(%{"type" => "hello", "version" => version} = frame, schema) do
    case version do
      @version -> check_schema(frame, schema)
      n when n in 0..4_294_967_295 -> {:unsupported_version, n}
      _ -> schema_error(frame)
    end
  end

  defp check_docket(frame, schema), do: check_schema(frame, schema)

  defp check_schema(frame, schema) do
    if valid?(schema, frame), do: {:ok, frame}, else: schema_error(frame)
  end

  defp schema_error(%{"id" => id}) when is_binary(id), do: {:invalid, "schema", id}
  defp schema_error(_frame), do: {:invalid, "schema", nil}

  def encode(frame, schemas) do
    line = JSON.encode!(frame)

    with true <- String.valid?(line),
         {:ok, ^frame} <- JSON.decode(line),
         true <- valid?(schemas.foreman, frame) do
      {:ok, line}
    else
      _ -> :invalid
    end
  rescue
    Protocol.UndefinedError -> :invalid
    ArgumentError -> :invalid
  end

  defp valid?(schema, frame), do: match?({:ok, _}, JSV.validate(frame, schema, cast: false))
end
