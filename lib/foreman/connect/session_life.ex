defmodule Foreman.Connect.SessionLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:offline)
  state(:offline)
  state(:awaiting_hello)
  state(:ready)

  event(:opened)
  event(:line)
  event(:greeted)
  event(:request)
  event(:retry)
  event(:lost)

  effects([
    :send_hello,
    :read_greeting,
    :receive_line,
    :reset_delay,
    :send_request,
    :retry_pending,
    :reconnect
  ])

  transition(:opened, from: :offline, to: :awaiting_hello, do: [send_hello: nil])
  invalid(:opened, from: :any)

  transition(:line, from: :awaiting_hello, to: :stay, do: [read_greeting: nil])
  transition(:line, from: :ready, to: :stay, do: [receive_line: nil])
  invalid(:line, from: :offline)

  transition(:greeted, from: :awaiting_hello, to: :ready, do: [reset_delay: nil])
  invalid(:greeted, from: :any)

  transition(:request, from: :ready, to: :stay, do: [send_request: nil])
  invalid(:request, from: :any)

  transition(:retry, from: :ready, to: :stay, do: [retry_pending: nil])
  invalid(:retry, from: :any)

  transition(:lost, from: :any, to: :offline, do: [reconnect: nil])
end
