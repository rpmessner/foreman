defmodule Foreman.Connect.Handler do
  @moduledoc "Receives a session's Docket effects."

  @doc """
  For `{:offer, frame}`, return `:accept` to take the offer; anything else
  declines it. Make only the decision here. `{:start, frame}` follows after
  the run is saved and the session has attempted to send the ACK. Other
  effects are notifications and their return values are ignored.
  """
  @callback handle(effect :: term(), argument :: term()) :: term()
end
