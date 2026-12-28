defmodule Foreman.FactorySpec.Check do
  @moduledoc false

  alias Foreman.FactorySpec

  def main([folder]) do
    case FactorySpec.load(folder) do
      {:ok, _factory} ->
        IO.puts("Factory is valid.")

      {:error, problems} ->
        Enum.each(problems, fn %{file: file, location: location, message: message} ->
          IO.puts(:stderr, one_line("#{file}:#{location}: #{message}"))
        end)

        System.halt(1)
    end
  end

  def main(_args) do
    IO.puts(:stderr, "Usage: foreman check <factory folder>")
    System.halt(2)
  end

  defp one_line(text) do
    String.replace(text, ~r/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u, fn character ->
      character |> String.to_charlist() |> hd() |> Integer.to_string(16) |> then(&"\\u{#{&1}}")
    end)
  end
end
