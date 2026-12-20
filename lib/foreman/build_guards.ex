defmodule Foreman.BuildGuards do
  @moduledoc "Pure guard implementations for the generated build table."

  def check(:clear, data, _payload), do: match?(%{clear: true}, data)

  def check(:go_unclaimed_slot_free_and_digest_matches, data, _payload) do
    match?(%{clear: true, go: true, unclaimed: true, slot_free: true, digest_matches: true}, data)
  end

  def check(:not_visible_or_picked_or_specified, data, _payload),
    do: data[:visible] == false or data[:picked] == true or data[:specified] == true

  def check(:visible_and_not_picked, data, _payload),
    do: data[:visible] == true and data[:picked] != true and data[:specified] != true

  def check(:visible, data, _payload), do: data[:visible] == true
  def check(:not_visible, data, _payload), do: data[:visible] == false

  def check(:approve_names_current_head, data, _payload),
    do:
      is_binary(data[:current_head]) and Regex.match?(~r/\A[0-9a-f]{40}\z/, data.current_head) and
        data[:approved_head] == data.current_head

  def check(:regate_passes, data, _payload), do: data[:regate] == "pass"
  def check(:regate_fails, data, _payload), do: data[:regate] == "fail"

  # The edge alternative in the pinned row is being removed in sk-xr6.36.
  def check(:return_to_or_edge, data, _payload),
    do:
      is_atom(data[:return_to]) and data[:return_to] != nil and data[:target] == data[:return_to]

  def check(name, _data, _payload), do: raise("runner guard #{name}/2 is not implemented")
end
