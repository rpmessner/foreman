defmodule Foreman.Fsm.Runtime do
  @moduledoc false

  def step(machine, module, state, event, data) do
    {name, payload} =
      case event do
        {name, payload} when is_atom(name) -> {name, payload}
        name when is_atom(name) -> {name, nil}
        _ -> {nil, nil}
      end

    row =
      machine.choices
      |> Map.get({state, name}, [])
      |> Enum.find(fn row ->
        Enum.all?(List.wrap(row.guard), &(apply(module, &1, [data, payload]) == true))
      end)

    case row do
      %{kind: :ignore} ->
        {state, []}

      %{kind: :transition} = row ->
        with {:ok, next} <- destination(row.to, state, data) do
          fx =
            if next == state,
              do: row.effects,
              else:
                machine.state_effects[state].exit ++
                  row.effects ++ machine.state_effects[next].enter

          {next, fx}
        end

      _ ->
        {:error, {:invalid, state, event}}
    end
  end

  defp destination({:data, key, allowed}, _state, data) do
    value = if is_map(data), do: Map.get(data, key)
    if value in allowed, do: {:ok, value}, else: {:error, {:invalid_destination, key, value}}
  end

  defp destination(:stay, state, _data), do: {:ok, state}
  defp destination(to, _state, _data), do: {:ok, to}
end
