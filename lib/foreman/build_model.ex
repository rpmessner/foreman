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
  stages = {"start": blueprint["start"], **blueprint["stages"]}
  edges = [(source, target) for source, stage in stages.items()
           for target in extract(stage["to"], source, errors)]
  research_edges = [(source, edge["stage"]) for source, stage in stages.items()
                    for edge in stage["to"] if isinstance(edge, dict)
                    and edge.get("x-house", {}).get("ticketLabel") == "wayfinder:research"]
  if errors:
      sys.exit("\\n".join(errors))
  abandon = factory.get("x-house", {}).get("abandon")
  print(json.dumps(dict(
      initial=runner["initial"],
      stages={runner["initial"]: "start", **dict.fromkeys(runner["end_states"], "end"),
              **{state: stage for stage, states in runner["stages"].items() for state in states}},
      interrupts=list(runner["interrupts"]), ends=runner["end_states"], edges=edges,
      research_edges=research_edges,
      wildcard=[abandon["from"], abandon["to"]] if abandon else [])))
  """

  def render_pinned!(rows \\ BuildMachine.__fsm__(:rows)) do
    FactorySnapshot.with_pinned!(fn snapshot ->
      digest = Base.encode16(:crypto.hash(:sha256, snapshot.factory), case: :lower)

      unless snapshot.pin == BuildMachine.pin() and
               digest == snapshot.digest and digest == BuildMachine.digest() do
        raise ArgumentError,
              "factory.pin and the compiled table do not match the pinned blueprint; " <>
                "verify factory.pin and run mix foreman.factory.generate"
      end

      args = [
        "-I",
        "-c",
        @blueprint_adapter,
        Path.join(snapshot.dir, "check_factory.py"),
        Path.join(snapshot.dir, "factory/factory.yaml")
      ]

      graph =
        case System.cmd("python3", args, stderr_to_stdout: true) do
          {json, 0} -> JSON.decode!(json)
          {output, _} -> raise ArgumentError, "cannot read pinned blueprint:\n#{output}"
        end

      render(rows, %{
        initial: graph["initial"],
        stages: graph["stages"],
        interrupts: graph["interrupts"],
        ends: graph["ends"],
        edges: graph["edges"],
        research_edges: graph["research_edges"],
        wildcard: graph["wildcard"]
      })
    end)
  end

  def render(rows, graph) do
    actions =
      rows
      |> Enum.sort_by(&{&1.rank, &1.id})
      |> Enum.flat_map_reduce(%{}, &render_row/2)
      |> elem(0)

    graph_text = [
      "InitialState == #{quote_value(graph.initial)}\n",
      "StageMap == [#{Enum.map_join(Enum.sort(graph.stages), ", ", fn {state, stage} -> "#{state} |-> #{quote_value(stage)}" end)}]\n",
      "Interrupts == #{set(graph.interrupts)}\n",
      "Ends == #{set(graph.ends)}\n",
      "Edges == {#{Enum.map_join(graph.edges, ", ", fn
        [a, b] -> tuple(a, b)
        {a, b} -> tuple(a, b)
      end)}}\n",
      "ResearchEdges == {#{Enum.map_join(Map.get(graph, :research_edges, []), ", ", fn [a, b] -> tuple(a, b) end)}}\n",
      "AbandonEdge == <<#{Enum.map_join(graph.wildcard, ", ", &quote_value/1)}>>\n",
      "TableEvents == #{row_names(rows, :events)}\n",
      "TableGuards == #{row_names(rows, :guard)}\n"
    ]

    IO.iodata_to_binary([
      "---- MODULE Runner ----\nEXTENDS Integers, Sequences, TLC\n",
      graph_text,
      "\n",
      @fragment,
      "\n",
      Enum.map(actions, fn {name, body} -> [name, " == ", body, "\n"] end),
      "\nNext == OwnerGo \\/ OwnerApproves \\/ Ended",
      Enum.map(actions, fn {name, _} -> ["\n  \\/ ", name] end),
      "\n\nSpec == Init /\\ [][Next]_vars\n====\n"
    ])
  end

  defp row_names(rows, field),
    do: rows |> Enum.flat_map(&List.wrap(&1[field])) |> Enum.uniq() |> set()

  # The FSM selects the first passing guard for a pair, before resolving its destination.
  # An invalid row blocks any later choice but contributes no state transition.
  defp render_row(row, choices) do
    pairs = for event <- row.events, state <- row.from_states, do: {state, event}

    Enum.flat_map_reduce(pairs, choices, fn {state, event} = pair, acc ->
      prior = Map.get(acc, pair, [])
      next = Map.put(acc, pair, [row.guard | prior])

      if row.kind == :invalid or nil in prior do
        {[], next}
      else
        suffix =
          event
          |> Atom.to_string()
          |> String.replace("?", "Question")
          |> String.replace("!", "Bang")

        name = "Row#{row.id}_#{suffix}"
        name = if length(row.from_states) == 1, do: name, else: "#{name}_#{state}"
        checks = [guards(row.guard) | Enum.map(prior, &("~(" <> guards(&1) <> ")"))]
        {[{name, bind_payload(event) <> action(row, state, event, checks)}], next}
      end
    end)
  end

  defp action(%{kind: :ignore}, state, _event, checks) do
    Enum.join(["st = #{quote_value(state)}" | checks] ++ ["UNCHANGED vars"], " /\\ ")
  end

  defp action(%{kind: :transition} = row, state, event, checks) do
    notes = Keyword.get(row.opts, :notes, [])
    {dest, allowed} = destination(row.to)

    "Choose(#{quote_value(state)}, #{quote_value(event)}, #{dest}, #{quote_value(notes[:via] || "none")}, " <>
      "#{if notes[:reenter], do: "TRUE", else: "FALSE"}, " <>
      "#{if notes[:generated_from], do: "TRUE", else: "FALSE"}, target, #{Enum.join(checks ++ allowed, " /\\ ")})"
  end

  defp bind_payload(event), do: "\\E target \\in Payloads(#{quote_value(event)}): "

  defp destination({:data, :return_to, allowed}), do: {"ret", ["ret \\in #{set(allowed)}"]}
  defp destination({:data, :target, allowed}), do: {"target", ["target \\in #{set(allowed)}"]}
  defp destination(:stay), do: {"st", []}
  defp destination(state), do: {quote_value(state), []}

  defp guards(nil), do: "TRUE"

  defp guards(names),
    do: Enum.map_join(List.wrap(names), " /\\ ", &"Guard(#{quote_value(&1)}, target)")

  defp tuple(a, b), do: "<<#{quote_value(a)}, #{quote_value(b)}>>"
  defp set(items), do: "{" <> Enum.map_join(items, ", ", &quote_value/1) <> "}"
  defp quote_value(value), do: JSON.encode!(to_string(value))
end
