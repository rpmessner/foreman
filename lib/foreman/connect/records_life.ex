defmodule Foreman.Connect.RecordsLife do
  @moduledoc false
  use Foreman.Fsm

  initial(:snapshot)
  state(:snapshot)
  state(:publishing)
  state(:waiting)
  state(:approved)
  state(:dispatched)
  state(:syncing)
  state(:cleaning)
  state(:complete)

  event(:reconcile)
  event(:snapshot_saved)
  event(:asked)
  event(:approved)
  event(:dispatch)
  event(:verified)
  event(:clean)
  event(:complete)

  effects([:snapshot, :publish, :merge, :verify, :sync, :cleanup])

  transition(:reconcile, from: :snapshot, to: :stay, do: [snapshot: nil])
  transition(:reconcile, from: :publishing, to: :stay, do: [publish: nil])
  ignore(:reconcile, from: [:waiting, :complete])
  transition(:reconcile, from: :approved, to: :stay, do: [merge: nil])
  transition(:reconcile, from: :dispatched, to: :stay, do: [verify: nil])
  transition(:reconcile, from: :syncing, to: :stay, do: [sync: nil])
  transition(:reconcile, from: :cleaning, to: :stay, do: [cleanup: nil])

  transition(:snapshot_saved, from: :snapshot, to: :publishing)
  transition(:asked, from: :publishing, to: :waiting)
  transition(:approved, from: :waiting, to: :approved)
  transition(:dispatch, from: :approved, to: :dispatched)
  transition(:verified, from: [:approved, :dispatched], to: :syncing)

  transition(:clean,
    from: [:snapshot, :publishing, :waiting, :approved, :dispatched, :syncing],
    to: :cleaning
  )

  transition(:complete, from: [:snapshot, :cleaning], to: :complete)

  invalid(:snapshot_saved, from: :any)
  invalid(:asked, from: :any)
  invalid(:approved, from: :any)
  invalid(:dispatch, from: :any)
  invalid(:verified, from: :any)
  invalid(:clean, from: :any)
  invalid(:complete, from: :any)
end
