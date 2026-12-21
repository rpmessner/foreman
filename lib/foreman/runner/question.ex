defmodule Foreman.Runner.Question do
  @moduledoc false

  alias Foreman.Runner.{Packet, Records}

  @contract_missing "skills validate_result.py answerer contract is unavailable; no answer relayed"
  @max_bytes 16_384

  def unavailable, do: @contract_missing

  def route(paths, <<"[", _::binary>> = line) when byte_size(line) <= @max_bytes do
    with true <- String.valid?(line),
         [_, ticket, text] <-
           Regex.run(
             ~r/\A\[([a-z0-9][a-z0-9_.-]*) question\] ([^\r\n]+)\z/,
             String.trim_trailing(line, "\n") |> String.trim_trailing("\r")
           ),
         [repo] <- Enum.filter(paths, &recorded?(&1, ticket)) do
      {repo, ticket, text}
    else
      _ -> nil
    end
  end

  def route(_paths, _line), do: nil

  defp recorded?(repo, ticket) do
    Records.ticket?(ticket) and regular?(Path.join([repo, "builds", ticket, "loop.md"]))
  end

  def packet(opts, ctx) do
    fields = ctx.record.fields
    brief = Path.join(Packet.dir(ctx), Path.basename(fields["Brief"] || "brief.md"))
    ticket = Path.join([ctx.repo, "tickets", ctx.ticket <> ".md"])

    address = Foreman.Runner.Drive.terminal(opts)

    with true <- is_binary(address) and fields["Coordinator"] == address,
         true <- is_binary(fields["Terminal"]) and String.trim(fields["Terminal"]) != "",
         {:ok, question} <- text(ctx.data.question, fields["Worktree"], ctx.ticket),
         {:ok, brief_text} <- read(brief, 1_048_576),
         {:ok, ticket_text} <- read(ticket, 1_048_576) do
      specs = specs(opts, ctx.repo, brief_text <> "\n" <> ticket_text)
      {:ok, question, [brief, ticket | specs]}
    else
      _ ->
        {:error, {:question_unavailable, "cannot verify question, build route, brief or ticket"}}
    end
  end

  defp specs(opts, repo, records) do
    for [path] <- Regex.scan(~r{docs/specs/[a-zA-Z0-9_/-]+(?:\.[a-zA-Z0-9_-]+)*\.md\b}, records),
        not Enum.any?(Path.split(path), &(&1 in [".", ".."])),
        root <- [repo, Keyword.fetch!(opts, :skills_checkout)],
        file = Path.join(root, path),
        regular?(file),
        uniq: true,
        do: file
  end

  defp text(text, worktree, ticket) do
    if String.starts_with?(text, "/") and String.ends_with?(text, "/question.md"),
      do: question_file(text, worktree, ticket),
      else: nonempty(text)
  end

  defp question_file(path, worktree, ticket) when is_binary(worktree) do
    build = Path.join([worktree, "builds", ticket])

    with true <- Path.type(worktree) == :absolute,
         true <- Path.join(build, "question.md") == path,
         true <- Enum.all?([worktree, Path.dirname(build), build], &directory?/1) do
      read(path, @max_bytes)
    else
      _ -> :error
    end
  end

  defp question_file(_path, _worktree, _ticket), do: :error

  defp read(path, max_bytes) do
    with {:ok, %{type: :regular, size: size}} when size <= max_bytes <- File.lstat(path),
         {:ok, bytes} when byte_size(bytes) <= max_bytes <- File.read(path) do
      nonempty(bytes)
    else
      _ -> :error
    end
  end

  defp nonempty(text) do
    if String.valid?(text) and not String.contains?(text, <<0>>) and String.trim(text) != "",
      do: {:ok, text},
      else: :error
  end

  defp regular?(path), do: match?({:ok, %{type: :regular}}, File.lstat(path))
  defp directory?(path), do: match?({:ok, %{type: :directory}}, File.lstat(path))
end
