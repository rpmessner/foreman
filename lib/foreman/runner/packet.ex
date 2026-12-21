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

  defp instructions("briefer", _ctx) do
    "Write a fills file for launch.py fill; do not launch the build. In Done when, " <>
      "include each authorized gate as a separate line in order, for example: Gate: `mix precommit`."
  end

  defp instructions("writer", %{to: :writing_pr}) do
    "Write `Title: <PR title>` on the first line, a blank line, then the complete Markdown PR body. " <>
      "Use the pr skill, including its final attribution. Do not publish."
  end

  defp instructions("writer", %{to: :closing}),
    do: "Write plain close-out evidence for the ticket close reason. Do not retire the build."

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
