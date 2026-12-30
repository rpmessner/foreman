defmodule Foreman.Connect.MissingCommands do
  @moduledoc false

  def read(%{"code" => "not_allowed", "message" => message}) when is_binary(message) do
    lines = message |> String.split("\n") |> Enum.reverse()

    case Enum.take_while(lines, &String.starts_with?(&1, "missing: ")) do
      [] ->
        :error

      fields ->
        fields
        |> Enum.reverse()
        |> Enum.map(&binary_part(&1, 9, byte_size(&1) - 9))
        |> decode()
    end
  end

  def read(_), do: :error

  defp decode(fields) do
    Enum.reduce_while(fields, {:ok, []}, fn field, {:ok, commands} ->
      with true <- String.starts_with?(field, "\"") and String.ends_with?(field, "\""),
           {:ok, command} when is_binary(command) <- JSON.decode(field),
           true <- String.trim(command) != "" and not String.contains?(command, <<0>>) do
        {:cont, {:ok, [command | commands]}}
      else
        _ -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, commands} -> {:ok, commands |> Enum.reverse() |> Enum.uniq()}
      :error -> :error
    end
  end
end
