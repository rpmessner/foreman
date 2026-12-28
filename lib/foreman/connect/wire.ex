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
         {:ok, frame} <- JSON.decode(line),
         true <- valid?(schemas.docket, frame) do
      {:ok, frame}
    else
      _ -> :invalid
    end
  end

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
