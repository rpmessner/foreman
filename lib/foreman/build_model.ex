defmodule Foreman.BuildModel do
  @moduledoc false

  alias Foreman.{BuildMachine, FactorySnapshot}

  @model_dir Path.expand("../../model", __DIR__)
  @external_resource Path.join(@model_dir, "Runner.tla")
  @fragment File.read!(@external_resource)

  @blueprint_adapter """
  import json, pathlib, runpy, sys
  checker = runpy.run_path(sys.argv[1])
  read = checker["parse_yaml_mapping"]
  extract = checker["_extract_edges"]
  factory = read(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
  blueprint, runner = factory["blueprint"], factory["x-runner"]
  errors = []
  edges = [(source, target)
           for source, stage in {"start": blueprint["start"], **blueprint["stages"]}.items()
           for target in extract(stage["to"], source, errors)]
  if errors:
      sys.exit("\\n".join(errors))
  abandon = factory.get("x-house", {}).get("abandon")
  print(json.dumps(dict(
      initial=runner["initial"],
      stages={runner["initial"]: "start", **dict.fromkeys(runner["end_states"], "end"),
              **{state: stage for stage, states in runner["stages"].items() for state in states}},
      interrupts=list(runner["interrupts"]), ends=runner["end_states"], edges=edges,
      wildcard=[abandon["from"], abandon["to"]] if abandon else [])))
  """

  def render_pinned! do
    FactorySnapshot.with_pinned!(fn snapshot ->
      {json, 0} = System.cmd("python3", ["-I", "-c", @blueprint_adapter,
        Path.join(snapshot.dir, "check_factory.py"), Path.join(snapshot.dir, "factory/factory.yaml")])
      graph = JSON.decode!(json)
      render(BuildMachine.__fsm__(:rows), %{
        initial: graph["initial"], stages: graph["stages"], interrupts: graph["interrupts"],
        ends: graph["ends"], edges: graph["edges"], wildcard: graph["wildcard"]
      })
    end)
  end

  def render(rows, graph) do
    actions =
      rows
      |> Enum.sort_by(&{&1.rank, &1.id})
      |> Enum.reduce({[], %{}}, fn row, {actions, choices} ->
        {new_actions, choices} = render_row(row, choices)
        {actions ++ new_actions, choices}
      end)
      |> elem(0)

    graph_text = [
      "InitialState == #{quote_value(graph.initial)}\n",
      "StageMap == [#{Enum.map_join(Enum.sort(graph.stages), ", ", fn {state, stage} -> "#{state} |-> #{quote_value(stage)}" end)}]\n",
      "Interrupts == #{set(graph.interrupts)}\n",
      "Ends == #{set(graph.ends)}\n",
      "Edges == {#{Enum.map_join(graph.edges, ", ", fn [a, b] -> tuple(a, b); {a, b} -> tuple(a, b) end)}}\n",
      "AbandonEdge == <<#{Enum.map_join(graph.wildcard, ", ", &quote_value/1)}>>\n"
    ]

    IO.iodata_to_binary([
      "---- MODULE Runner ----\nEXTENDS Integers, Sequences\n", graph_text, "\n", @fragment, "\n",
      recovery(rows, graph),
      Enum.map(actions, fn {name, body} -> [name, " == ", body, "\n"] end),
      "\nNext == OwnerGo \\/ OwnerApproves \\/ Ended",
      Enum.map(actions, fn {name, _} -> ["\n  \\/ ", name] end),
      "\n\nSpec == Init /\\ [][Next]_vars\n====\n"
    ])
  end

  defp recovery(rows, graph) do
    candidates =
      for row <- rows,
          row.kind == :transition,
          is_atom(row.to),
          notes = Keyword.fetch!(row.opts, :notes),
          !notes[:generated_from] and !notes[:via],
          state <- row.from_states,
          from_stage = graph.stages[to_string(state)], from_stage != nil,
          to_stage = graph.stages[to_string(row.to)], to_stage != nil,
          from_stage != to_stage or notes[:reenter],
          event <- row.events do
        payload = if event == :merge_failed, do: {"{FALSE, TRUE}", "fact"}, else: {"{\"none\"}", "fact"}
        {domain, fact} = payload
        guards = Enum.map_join(List.wrap(row.guard), " /\\ ", &"RowGuard(#{quote_value(&1)}, #{fact})")
        guards = if guards == "", do: "TRUE", else: guards
        "  \\/ source = #{quote_value(from_stage)} /\\ dest = #{quote_value(row.to)} /\\ (\\E #{fact} \\in #{domain}: #{guards})\n"
      end

    [
      "RecoveryRows(source, dest) ==\n  \\/ FALSE\n", Enum.uniq(candidates),
      "Guard(name, payload) == IF name = \"return_to_or_edge\" THEN\n",
      "  \\/ payload = ret\n",
      "  \\/ <<StageOf(st, ret), StageOf(payload, ret)>> \\in Edges\n",
      "     /\\ RecoveryRows(StageOf(st, ret), payload)\n",
      "  ELSE RowGuard(name, payload)\n\n"
    ]
  end

  defp render_row(row, choices) do
    for(event <- row.events, state <- row.from_states, do: {state, event})
    |> Enum.map_reduce(choices, fn pair, acc ->
      prior = Map.get(acc, pair, [])
      {{pair, prior}, Map.update(acc, pair, [row.guard], &[row.guard | &1])}
    end)
    |> then(fn {entries, choices} ->
      actions =
        for {{state, event}, prior} <- entries, row.kind == :transition, nil not in prior do
          name = "Row#{row.id}_#{event}"
          name = if length(row.from_states) == 1, do: name, else: "#{name}_#{state}"
          notes = Keyword.fetch!(row.opts, :notes)
          {dest, allowed} = destination(row.to)
          checks = [guards(row.guard) | Enum.map(prior, &("~(" <> guards(&1) <> ")"))] ++ allowed
          body = "Choose(#{quote_value(state)}, #{quote_value(event)}, #{dest}, #{quote_value(notes[:via] || "none")}, " <>
            "#{if notes[:reenter], do: "TRUE", else: "FALSE"}, " <>
            "#{if notes[:generated_from], do: "TRUE", else: "FALSE"}, #{Enum.join(checks, " /\\ ")})"
          body = case event do
            :recovery_resume -> "\\E target \\in DOMAIN StageMap \\cup {\"none\"}: " <> body
            :merge_failed -> "\\E target \\in BOOLEAN: " <> body
            _ -> "LET target == \"none\" IN " <> body
          end
          {name, body}
        end
      {actions, choices}
    end)
  end

  defp destination({:data, :return_to, allowed}), do: {"ret", ["ret \\in #{set(allowed)}"]}
  defp destination({:data, :target, allowed}), do: {"target", ["target \\in #{set(allowed)}"]}
  defp destination(:stay), do: {"st", []}
  defp destination(state), do: {quote_value(state), []}

  defp guards(nil), do: "TRUE"
  defp guards(names), do: Enum.map_join(List.wrap(names), " /\\ ", &"Guard(#{quote_value(&1)}, target)")
  defp tuple(a, b), do: "<<#{quote_value(a)}, #{quote_value(b)}>>"
  defp set(items), do: "{" <> Enum.map_join(items, ", ", &quote_value/1) <> "}"
  defp quote_value(value), do: JSON.encode!(to_string(value))
end
