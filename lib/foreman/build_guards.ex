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

  def check(:review_required_or_visible, data, payload),
    do: not check(:review_not_required_and_non_visible, data, payload)

  def check(:review_not_required_and_non_visible, data, _payload),
    do: match?(%{needs_review: false, visible: false}, data)

  def check(
        :research_ticket,
        %{ticket: id, ticket_record: %{"id" => id, "labels" => labels}},
        _payload
      )
      when is_binary(id) and is_list(labels),
      do: "wayfinder:research" in labels

  def check(:research_ticket, _data, _payload), do: false

  def check(:research_resources_retired, data, _payload) do
    match?(%{research_resources: %{worktree: :gone, branch: :gone, terminal: :gone}}, data)
  end

  # Row 34: docket's accepted, still pending abandonment names this ticket and the
  # build the loop record currently describes (same brief and terminal).
  def check(
        :pending_abandon_for_current_build,
        %{
          ticket: ticket,
          build: %{brief: "/" <> _ = brief, terminal: terminal},
          abandon: %{
            "kind" => "abandon",
            "state" => "pending",
            "ticket" => ticket,
            "id" => id,
            "reason" => reason,
            "acceptance" => acceptance,
            "build" => %{"brief" => brief, "terminal" => terminal}
          }
        },
        _payload
      )
      when is_binary(ticket) and is_binary(terminal) and is_binary(id) and is_binary(reason) and
             is_binary(acceptance) do
    Enum.all?([terminal, id, reason, acceptance], &(String.valid?(&1) and String.trim(&1) != "")) and
      not Regex.match?(~r/[\r\n\x00]/, id <> reason <> acceptance)
  end

  def check(:pending_abandon_for_current_build, _data, _payload), do: false

  def check(:approve_names_current_head, data, _payload),
    do:
      is_binary(data[:current_head]) and Regex.match?(~r/\A[0-9a-f]{40}\z/, data.current_head) and
        data[:approved_head] == data.current_head

  def check(:regate_passes, data, _payload), do: data[:regate] == "pass"
  def check(:regate_fails, data, _payload), do: data[:regate] == "fail"

  def check(:return_to_only, data, _payload),
    do:
      data[:target] == data[:return_to] and
        data[:return_to] in Foreman.BuildMachine.__fsm__(:states)

  def check(:matching_owner_stop, data, _payload) do
    with true <- matching_stop?(data),
         %{"waits_on" => "instruction:" <> id} <- data[:docket_hold] do
      data.stop.id == id and data.resume.status in ["recorded", "seen", "acting"]
    else
      _ -> false
    end
  end

  def check(name, _data, _payload), do: raise("runner guard #{name}/2 is not implemented")

  def matching_completed_resume?(data),
    do: matching_stop?(data) and data.resume.status == "done"

  defp matching_stop?(%{
         ticket: ticket,
         build: %{terminal: terminal, round: round},
         hold: %{"cause" => "owner", "fact" => "stop instruction " <> id, "state" => state},
         return_to: target,
         stop: %{
           id: id,
           ticket: ticket,
           kind: "stop",
           terminal: terminal,
           round: round,
           status: "done",
           last: last
         },
         resume: %{id: resume, ticket: ticket, kind: "resume", status: _, first: first},
         newer_stop?: false
       })
       when is_binary(ticket) and is_binary(terminal) and is_integer(round) and round > 0 and
              is_binary(resume) and id != resume and is_integer(last) and is_integer(first) and
              last >= 0 and first > last and is_atom(target) and is_binary(state) do
    state == Atom.to_string(target) and
      Regex.match?(~r/\At[a-zA-Z0-9]+\z/, terminal) and
      Enum.all?([id, resume], &Regex.match?(~r/\A[0-9a-f]{12}\z/, &1))
  end

  defp matching_stop?(_), do: false
end
