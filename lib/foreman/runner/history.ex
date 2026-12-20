defmodule Foreman.Runner.History do
  @moduledoc false

  alias Foreman.Runner.Records

  def destination_inference_fact, do: "input inferred from coordinator destination"

  def tickets(repo) do
    root = Path.join(repo, "builds")

    case File.lstat(root) do
      {:ok, %{type: :directory}} ->
        with {:ok, names} <- File.ls(root) do
          tickets =
            Enum.filter(
              names,
              &(File.lstat(Path.join([root, &1, "loop.md"])) != {:error, :enoent})
            )

          case Enum.find(tickets, &(not Records.ticket?(&1))) do
            nil -> {:ok, Enum.sort(tickets)}
            name -> {:error, "invalid ticket directory #{inspect(name)}"}
          end
        end

      {:error, :enoent} ->
        {:ok, []}

      _ ->
        {:error, "cannot read builds directory"}
    end
  end

  def read(repo, ticket) do
    dir = Path.join([repo, "builds", ticket])
    path = Path.join(dir, "loop.md")

    with true <- Records.ticket?(ticket),
         {:ok, %{type: :directory}} <- File.lstat(Path.dirname(dir)),
         {:ok, %{type: :directory}} <- File.lstat(dir),
         {:ok, %{type: :regular}} <- File.lstat(path),
         {:ok, text} <- File.read(path) do
      parse(text)
    else
      _ -> :unavailable
    end
  end

  def parse(text) do
    Enum.reduce_while(String.split(text, "\n"), {:ok, %{log: [], watches: []}}, fn
      "- Stage log: " <> json, {:ok, acc} -> add(json, :log, acc)
      "- Runner: " <> json, {:ok, acc} -> add(json, :watches, acc)
      _, result -> {:cont, result}
    end)
    |> case do
      {:ok, acc} -> {:ok, Map.new(acc, fn {key, rows} -> {key, Enum.reverse(rows)} end)}
      error -> error
    end
  end

  def stages(history), do: Enum.filter(history.log, &stage?/1)

  def stage?(%{"kind" => "stage", "at" => at, "from" => from, "to" => to}),
    do: is_binary(at) and is_binary(from) and is_binary(to)

  def stage?(_), do: false

  def stage_key(stage), do: {stage["at"], stage["from"], stage["to"]}
  def watch_key(watch), do: {watch["entry_at"], watch["from"], watch["coordinator_to"]}

  def indexed_watches(stages, watches) do
    keys =
      stages
      |> Enum.map(&stage_key/1)
      |> Enum.with_index()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    stages = List.to_tuple(stages)

    for watch <- watches, {:ok, index} <- [watch_index(watch, stages, keys)], reduce: %{} do
      acc ->
        Map.update(acc, index, watch, fn old -> if old["agree"] == false, do: old, else: watch end)
    end
  end

  defp watch_index(watch, stages, keys) do
    key = watch_key(watch)

    case Enum.find(List.wrap(watch["facts"]), &match?("stage log index " <> _, &1)) do
      "stage log index " <> text ->
        with {index, ""} when index >= 0 and index < tuple_size(stages) <- Integer.parse(text),
             ^key <- stage_key(elem(stages, index)),
             do: {:ok, index}

      nil ->
        case keys[key] do
          [index] -> {:ok, index}
          _ -> :unavailable
        end
    end
  end

  defp add(json, key, acc) do
    case JSON.decode(json) do
      {:ok, %{"kind" => "watch"} = entry} when key == :watches ->
        if valid_watch?(entry), do: add_entry(acc, key, entry), else: {:halt, :unavailable}

      {:ok, %{"kind" => "stage"} = entry} when key == :log ->
        if stage?(entry), do: add_entry(acc, key, entry), else: {:halt, :unavailable}

      {:ok, %{"kind" => _} = entry} when key == :log ->
        add_entry(acc, key, entry)

      {:ok, %{"kind" => _}} ->
        {:cont, {:ok, acc}}

      _ ->
        {:halt, :unavailable}
    end
  end

  defp add_entry(acc, key, entry), do: {:cont, {:ok, Map.update!(acc, key, &[entry | &1])}}

  defp valid_watch?(entry) do
    Enum.all?(
      ~w(entry_at from coordinator_to runner_version factory_digest),
      &is_binary(entry[&1])
    ) and
      is_boolean(entry["agree"]) and (entry["runner_to"] == nil or is_binary(entry["runner_to"])) and
      is_list(entry["facts"]) and Enum.all?(entry["facts"], &is_binary/1)
  end
end
