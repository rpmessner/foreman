defmodule Foreman.Runner.Disagreement do
  @moduledoc false

  alias Foreman.Runner.{Commands, Lines}

  @external_resource Path.expand("../../../priv/watch_disagreement.txt", __DIR__)
  @template File.read!(@external_resource)

  def file(_opts, _repo, _ticket, _index, _watch, nil), do: :ok

  def file(opts, repo, ticket, index, %{"agree" => false} = watch, tickets) do
    entry_at = watch["entry_at"]
    title = "Foreman disagreed on #{ticket} stage change #{index + 1} (#{entry_at})"
    marker = "Foreman disagreement: #{ticket}, stage log index #{index}, #{entry_at}"

    unless Enum.any?(tickets, fn {_id, row} ->
             row["type"] == "bug" and row["discovered_from"] == ticket and
               (row["title"] == title or has_marker?(row["body"], marker))
           end) do
      fields = %{
        "ticket" => ticket,
        "index" => index + 1,
        "marker" => marker,
        "runner_to" => watch["runner_to"] || "no next stage",
        "facts" => Enum.map_join(watch["facts"], "\n", &"- #{single_line(&1)}")
      }

      body =
        Regex.replace(~r/\{\{(\w+)\}\}/, @template, fn _, key ->
          if key == "facts",
            do: fields[key],
            else: single_line(fields[key] || Map.fetch!(watch, key))
        end)

      case Commands.docket(opts, repo, [
             "new",
             title,
             "--type",
             "bug",
             "--discovered-from",
             ticket,
             "--body",
             body,
             "--json"
           ]) do
        {:ok, %{"id" => _}} ->
          :ok

        reason ->
          Lines.watch_issue(
            opts,
            repo,
            ticket,
            "file disagreement",
            inspect(reason, limit: 5, printable_limit: 240)
          )
      end
    end

    :ok
  end

  def file(_opts, _repo, _ticket, _index, _watch, _tickets), do: :ok

  defp has_marker?(body, marker) when is_binary(body),
    do: marker in String.split(body, ["\r\n", "\n"])

  defp has_marker?(_, _), do: false

  defp single_line(value), do: value |> to_string() |> String.replace(~r/[\r\n]/, " ")
end
