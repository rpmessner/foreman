defmodule Foreman.FactorySpec.Check do
  @moduledoc false

  alias Foreman.FactorySpec

  def main(args) do
    case run(args) do
      0 -> :ok
      status -> System.halt(status)
    end
  end

  def run([folder]) do
    case FactorySpec.load(folder) do
      {:ok, _factory} ->
        IO.puts("Factory is valid.")
        0

      {:error, problems} ->
        print_problems(problems)
        1
    end
  end

  def run(_args) do
    IO.puts(:stderr, "Usage: foreman check <factory folder>")
    2
  end

  def print_problems(problems) do
    Enum.each(problems, fn %{file: file, location: location, message: message} ->
      IO.puts(:stderr, one_line("#{file}:#{location}: #{message}"))
    end)
  end

  def one_line(text) do
    String.replace(text, ~r/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u, fn character ->
      character |> String.to_charlist() |> hd() |> Integer.to_string(16) |> then(&"\\u{#{&1}}")
    end)
  end
end
