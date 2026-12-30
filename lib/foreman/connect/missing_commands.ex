defmodule Foreman.Connect.MissingCommands do
  @moduledoc false

  def read(%{"code" => "not_allowed", "message" => message}) when is_binary(message) do
    lines = message |> String.split("\n") |> Enum.reverse()

    case Enum.take_while(lines, &String.starts_with?(&1, "missing: ")) do
      [] ->
        legacy(message)

      fields ->
        fields
        |> Enum.reverse()
        |> Enum.map(&binary_part(&1, 9, byte_size(&1) - 9))
        |> decode(&JSON.decode/1)
    end
  end

  def read(_), do: :error

  # Compatibility for Docket before docket-uba.12. Rust debug strings use
  # \u{...} and \0 instead of JSON escapes for non-printable characters.
  defp legacy("Required after-merge commands not reported: {" <> rest) do
    string = ~S/"(?:[^"\\\x00-\x1f]|\\(?:["\\nrt0]|u\{[0-9a-f]{1,6}\}))*"/

    if Regex.match?(Regex.compile!("\\A#{string}(?:, #{string})*\\}\\.\\z"), rest) do
      Regex.scan(Regex.compile!(string), rest)
      |> List.flatten()
      |> decode(&decode_debug/1)
    else
      :error
    end
  end

  defp legacy(_), do: :error

  defp decode(fields, decoder) do
    Enum.reduce_while(fields, {:ok, []}, fn field, {:ok, commands} ->
      with true <- String.starts_with?(field, "\"") and String.ends_with?(field, "\""),
           {:ok, command} when is_binary(command) <- decoder.(field),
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

  defp decode_debug(field) do
    # Consume escaped backslashes as pairs so a literal "\\u{...}" is unchanged.
    json =
      Regex.replace(~r/\\(?:u\{[0-9a-f]{1,6}\}|.)/, field, fn
        "\\u{" <> hex ->
          value = hex |> String.trim_trailing("}") |> String.to_integer(16)
          <<?", bytes::binary>> = JSON.encode!(<<value::utf8>>)
          binary_part(bytes, 0, byte_size(bytes) - 1)

        "\\0" ->
          "\\u0000"

        escape ->
          escape
      end)

    JSON.decode(json)
  rescue
    ArgumentError -> :error
  end
end
