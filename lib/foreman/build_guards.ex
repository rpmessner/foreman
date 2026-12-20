defmodule Foreman.BuildGuards do
  @moduledoc "Pure guard implementations for the generated build table."

  def check(:clear, data, _payload), do: match?(%{clear: true}, data)

  def check(:go_unclaimed_slot_free_and_digest_matches, data, _payload) do
    match?(%{clear: true, go: true, unclaimed: true, slot_free: true, digest_matches: true}, data)
  end

  def check(name, _data, _payload), do: raise("runner guard #{name}/2 is not implemented")
end
