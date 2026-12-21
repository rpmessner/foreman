defmodule Foreman.Runner.Packet do
  @moduledoc false

  def dir(ctx), do: Path.join([ctx.repo, "builds", ctx.ticket])
  def loop(ctx), do: Path.join(dir(ctx), "loop.md")

  def fields(ctx) do
    with {:ok, %{type: :regular}} <- File.lstat(loop(ctx)),
         {:ok, bytes} <- File.read(loop(ctx)) do
      {:ok, fields_in(bytes)}
    end
  end

  def fields_in(bytes) do
    for [key, value] <-
          Regex.scan(~r/^- ([A-Za-z][A-Za-z ]*): ([^\r\n]+)$/m, bytes, capture: :all_but_first),
        into: %{},
        do: {key, value}
  end

  def result(ctx, "reviewer", 1), do: Path.join(dir(ctx), "review.md")
  def result(ctx, "reviewer", round), do: Path.join(dir(ctx), "review-r#{round}.md")

  def result(ctx, worker, round),
    do: Path.join([dir(ctx), "evidence", "runner-#{worker}-#{round}-result.md"])

  def last_result_round(ctx, "reviewer" = worker) do
    result_rounds(ctx, worker, dir(ctx), ~r/\Areview(?:-r(\d+))?\.md\z/)
  end

  def last_result_round(ctx, worker) do
    pattern = Regex.compile!("\\Arunner-#{Regex.escape(worker)}-(\\d+)-result\\.md\\z")
    result_rounds(ctx, worker, Path.join(dir(ctx), "evidence"), pattern)
  end

  defp result_rounds(ctx, worker, folder, pattern) do
    with {:ok, %{type: :directory}} <- File.lstat(folder),
         {:ok, names} <- File.ls(folder) do
      Enum.reduce(names, 0, fn name, max_round ->
        case Regex.run(pattern, name, capture: :all_but_first) do
          nil ->
            max_round

          digits ->
            round = (List.first(digits) || "1") |> String.to_integer()
            # prepare preserves old result files but not their receipts. A surviving packet
            # can be an unrecorded launch; leave that round occupied and let write refuse it.
            if File.lstat(packet_path(ctx, worker, round)) == {:error, :enoent},
              do: max(round, max_round),
              else: max_round
        end
      end)
    else
      _ -> 0
    end
  end

  def discard(ctx, worker, round) do
    path = packet_path(ctx, worker, round)

    with {:ok, %{type: :directory}} <- File.lstat(Path.dirname(path)),
         {:ok, %{type: :regular}} <- File.lstat(path) do
      File.rm(path)
    end
  end

  def write(ctx, worker, round, head, inputs) do
    path = packet_path(ctx, worker, round)
    folder = Path.dirname(path)
    result = result(ctx, worker, round)

    text = """
    # #{worker} packet

    Ticket: #{ctx.ticket}
    Round: #{round}
    Head: #{head}
    Result: #{result}

    #{instructions(worker, ctx)}

    ## Inputs
    #{Enum.map_join(inputs, "\n", &"- #{&1}")}

    #{ctx[:packet_evidence] || ""}
    """

    with :ok <- directory(folder),
         {:error, :enoent} <- File.lstat(result),
         :ok <- File.write(path, text, [:exclusive]) do
      {:ok, path}
    else
      {:ok, _} -> {:error, {:existing_result, result}}
      error -> error
    end
  end

  defp packet_path(ctx, worker, round),
    do: Path.join([dir(ctx), "evidence", "runner-#{worker}-#{round}.md"])

  defp instructions("briefer", ctx) do
    design =
      if is_binary(ctx[:design_line]),
        do: "\nUnder `## Design` write exactly:\n\n#{ctx.design_line}\n",
        else: ""

    "Write a fills file for launch.py fill; do not launch the build. In Done when, " <>
      "include each authorized gate as a separate line in order, for example: Gate: `mix precommit`." <>
      design
  end

  defp instructions("writer", %{to: :writing_pr}) do
    "Write `Title: <PR title>` on the first line, a blank line, then the complete Markdown PR body. " <>
      "Use the pr skill, including its final attribution. Do not publish."
  end

  defp instructions("writer", %{to: :closing}),
    do: "Write plain close-out evidence for the ticket close reason. Do not retire the build."

  defp instructions("presenter", %{to: :designing}) do
    "Review only the named PNGs against the design pack. Publish only those captures via " <>
      "the pr skill's pr-assets procedure; never push or change the prototype branch. " <>
      "At the result path write one `Image: <pinned raw URL>` line per capture and nothing else. " <>
      "After verifying the pins send the full pr-assets commit SHA to the listed builder terminal."
  end

  defp instructions("presenter", %{to: :trying, ticket: ticket}) do
    "Prepare and record try-it from the listed worktree at the packet Head, using owner " <>
      "`try-it-#{ticket}` and the report's try-it inputs. Leave the preview running. Do not publish. " <>
      "Write `Outcome: presented` (or `Outcome: try_failed` if it could not be demonstrated), then " <>
      "`Head: <packet Head>` on the second line, a blank line, and the evidence or failure details."
  end

  defp instructions("reviewer", %{to: :design_review} = ctx) do
    "Review the mockups against the design pack, pinned captures, spec, brief and report. " <>
      "Do not require product build gates or edit the prototype. Use the standard verdict format " <>
      "for ticket #{ctx.ticket}, the exact head and base, and your own reviewer terminal."
  end

  defp instructions("reviewer", ctx) do
    "Review the exact head and base in this packet. Assign the verdict to ticket #{ctx.ticket}. " <>
      "Use your current Herdr address in reviewer.terminal. A missing gate log or receipt is not a pass."
  end

  defp instructions(worker, _ctx), do: "Write the #{worker} result to the named result path."

  defp directory(folder) do
    case File.lstat(folder) do
      {:ok, %{type: :directory}} -> :ok
      {:error, :enoent} -> File.mkdir(folder)
      _ -> {:error, :unsafe_packet_directory}
    end
  end
end
