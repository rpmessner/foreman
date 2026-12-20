defmodule Foreman.FactoryGenerator do
  @moduledoc false

  alias Foreman.FactorySnapshot

  # The adapter only preserves YAML declaration order and selects x-runner.
  @adapter """
  import json
  import pathlib
  import runpy
  import sys

  parse = runpy.run_path(sys.argv[1])["parse_yaml_mapping"]
  runner = parse(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))["x-runner"]
  runner["stages"] = list(runner["stages"].values())
  runner["interrupts"] = list(runner["interrupts"])
  print(json.dumps(runner))
  """

  def generate(factory, pin, parser) do
    digest = Base.encode16(:crypto.hash(:sha256, factory), case: :lower)
    runner = parse!(factory, parser)
    source = render(runner, pin, digest) |> Code.format_string!() |> IO.iodata_to_binary()
    {source <> "\n", digest}
  end

  def compare(path, expected) do
    case File.read(path) do
      {:ok, ^expected} -> :ok
      _ -> {:error, "#{path} differs from pinned generation; run mix foreman.factory.generate"}
    end
  end

  defp parse!(factory, parser) do
    FactorySnapshot.in_temp_dir(fn dir ->
      checker_path = Path.join(dir, "check_factory.py")
      factory_path = Path.join(dir, "factory.yaml")
      File.write!(checker_path, parser)
      File.write!(factory_path, factory)

      case System.cmd("python3", ["-I", "-c", @adapter, checker_path, factory_path],
             stderr_to_stdout: true
           ) do
        {json, 0} -> JSON.decode!(json)
        {output, _} -> raise ArgumentError, "cannot parse pinned x-runner:\n#{output}"
      end
    end)
  end

  defp render(runner, pin, digest) do
    %{
      "initial" => initial,
      "stages" => stages,
      "interrupts" => interrupts,
      "end_states" => ends,
      "rows" => rows
    } = runner

    staged = List.flatten(stages)
    active = staged ++ interrupts
    states = [initial] ++ staged ++ ends ++ interrupts
    state_set = MapSet.new(states)
    ask_sources = for row <- rows, row["to"] == "asked", do: row["from"]

    events =
      rows
      |> Enum.flat_map(fn row -> Enum.map(List.wrap(row["event"]), &{&1, row["source"]}) end)
      |> Enum.uniq()

    guards = rows |> Enum.flat_map(&List.wrap(&1["guard"])) |> Enum.uniq()
    effects = rows |> Enum.flat_map(&Map.fetch!(&1, "effects")) |> Enum.uniq()

    declarations = [
      "initial(#{atom(initial)})\n",
      for(state <- states, do: "state(#{atom(state)})\n"),
      for({event, actor} <- events, do: "event(#{atom(event)}, source: #{source(actor)})\n"),
      for(guard <- guards, do: "guard(#{atom(guard)})\n"),
      "effects(#{atoms(effects)})\n"
    ]

    rows =
      Enum.map(
        rows,
        &Map.update!(&1, "from", fn from -> if from == "*", do: active, else: from end)
      )

    targets = %{
      "return_to" => staged,
      "target" => staged ++ ends,
      "asked_return" => ask_sources |> List.flatten() |> Enum.uniq()
    }

    transitions = for row <- rows, do: transition(row, targets, state_set)
    fallbacks = fallbacks(rows, states, active, events)

    stubs =
      for guard <- guards do
        name = valid_name!(guard)
        "def #{name}(_data, _payload), do: raise(\"runner guard #{name}/2 is not implemented\")\n"
      end

    IO.iodata_to_binary([
      "# Generated from skills #{pin}. Do not edit; run mix foreman.factory.generate.\n",
      "# Blueprint SHA-256: #{digest}\n",
      "defmodule Foreman.BuildMachine do\n",
      "@moduledoc \"Generated per-build transition table; guard behavior is not wired yet.\"\n",
      "use Foreman.Fsm\n",
      "def pin, do: #{inspect(pin)}\n",
      "def digest, do: #{inspect(digest)}\n\n",
      declarations,
      "\n",
      transitions,
      "\n# Generated coverage: observed misses use spec row 35 where it can hold.\n",
      fallbacks,
      "\n",
      stubs,
      "end\n"
    ])
  end

  defp source("runner"), do: ":claimed"
  defp source(actor) when actor in ["agent", "owner", "world"], do: ":observed"

  defp transition(row, targets, states) do
    %{"from" => from, "event" => event, "to" => to, "source" => actor, "effects" => effects} = row

    to =
      cond do
        to == "return_to" and from == "asked" ->
          "{:data, :return_to, #{atoms(targets["asked_return"])}}"

        to in ["target", "return_to"] ->
          "{:data, #{atom(to)}, #{atoms(Map.fetch!(targets, to))}}"

        MapSet.member?(states, to) ->
          atom(to)

        true ->
          raise ArgumentError, "unknown runner destination #{inspect(to)}"
      end

    guard = if row["guard"], do: ", guard: #{selector(row["guard"])}", else: ""
    via = if row["via"], do: ", via: #{inspect(row["via"])}", else: ""

    reenter =
      if Map.has_key?(row, "reenter"), do: ", reenter: #{inspect(row["reenter"])}", else: ""

    "transition(#{selector(event)}, from: #{selector(from)}, to: #{to}#{guard}, " <>
      "do: #{effects(effects)}, notes: [actor: #{atom(actor)}#{via}#{reenter}])\n"
  end

  defp fallbacks(rows, states, active, events) do
    decisive =
      for row <- rows,
          is_nil(row["guard"]),
          from <- List.wrap(row["from"]),
          event <- List.wrap(row["event"]),
          into: MapSet.new(),
          do: {from, event}

    [hold] = Enum.filter(rows, &("no_row" in List.wrap(&1["event"])))

    missing =
      for {event, actor} <- events,
          {kind, candidates} <-
            if(actor == "runner",
              do: [{:invalid, states}],
              else: [{:hold, active}, {:invalid, states -- active}]
            ),
          from = Enum.reject(candidates, &MapSet.member?(decisive, {&1, event})),
          from != [],
          do: {{kind, from}, event}

    # Group in first-encounter order; never rely on a map's enumeration order.
    groups = Enum.group_by(missing, &elem(&1, 0), &elem(&1, 1))

    for {kind, from} = key <- missing |> Enum.map(&elem(&1, 0)) |> Enum.uniq() do
      event = atoms(Map.fetch!(groups, key))

      case kind do
        :hold ->
          "transition(#{event}, from: #{atoms(from)}, to: #{atom(hold["to"])}, " <>
            "do: #{effects(hold["effects"])}, notes: [generated_from: \"spec row 35\"])\n"

        :invalid ->
          "invalid(\n#{event},\nfrom: #{atoms(from)}\n)\n"
      end
    end
  end

  defp selector(names) when is_list(names), do: atoms(names)
  defp selector(name), do: atom(name)
  defp atoms(names), do: "[" <> Enum.map_join(names, ", ", &atom/1) <> "]"
  defp effects(names), do: "[" <> Enum.map_join(names, ", ", &(valid_name!(&1) <> ": nil")) <> "]"
  defp atom(name), do: ":" <> valid_name!(name)

  defp valid_name!(name) do
    if is_binary(name) and Regex.match?(~r/\A[a-z][a-z0-9_]*[?!]?\z/, name),
      do: name,
      else: raise(ArgumentError, "invalid runner identifier #{inspect(name)}")
  end
end
