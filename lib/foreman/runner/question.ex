defmodule Foreman.Runner.Question do
  @moduledoc false

  alias Foreman.Runner.{Packet, Records}

  @contract_missing "skills validate_result.py answerer contract is unavailable; no answer relayed"
  @max_bytes 16_384

  def unavailable, do: @contract_missing

  def route(paths, <<"[", _::binary>> = line) do
    case Regex.run(~r/\A\[([^\]\r\n]*) question\](.*)\z/s, line) do
      [_, id, body] ->
        ticket = if byte_size(id) <= @max_bytes and Records.ticket?(id), do: id

        case message_text(line, body, ticket) do
          {:ok, text} -> route_to_repo(paths, ticket, text)
          {:error, reason} -> {:ignored, ticket, reason}
        end

      nil ->
        nil
    end
  end

  def route(_paths, _line), do: nil

  defp message_text(line, _body, _ticket) when byte_size(line) > @max_bytes,
    do: {:error, "message is too long"}

  defp message_text(_line, _body, nil), do: {:error, "invalid ticket"}

  defp message_text(_line, " " <> text, _ticket) do
    if String.valid?(text) do
      text = text |> String.trim_trailing("\n") |> String.trim_trailing("\r")

      cond do
        String.trim(text) == "" -> {:error, "empty question"}
        String.contains?(text, ["\r", "\n", <<0>>]) -> {:error, "invalid question text"}
        true -> {:ok, text}
      end
    else
      {:error, "invalid question text"}
    end
  end

  defp message_text(_line, body, _ticket) when body in ["", "\n", "\r\n"],
    do: {:error, "empty question"}

  defp message_text(_line, _body, _ticket), do: {:error, "invalid question text"}

  defp route_to_repo(:unavailable, ticket, _text),
    do: {:ignored, ticket, "tracked repos could not be read"}

  defp route_to_repo(paths, ticket, text) do
    case Enum.filter(paths, &regular?(Path.join([&1, "builds", ticket, "loop.md"]))) do
      [repo] -> {:question, repo, ticket, text}
      [] -> {:ignored, ticket, "no tracked repo records this ticket"}
      _ -> {:ignored, ticket, "more than one tracked repo records this ticket"}
    end
  end

  def packet(opts, ctx) do
    fields = ctx.record.fields
    brief = Path.join(Packet.dir(ctx), Path.basename(fields["Brief"] || "brief.md"))
    ticket = Path.join([ctx.repo, "tickets", ctx.ticket <> ".md"])

    address = Foreman.Runner.Drive.terminal(opts)

    with true <- is_binary(address) and fields["Coordinator"] == address,
         true <- is_binary(fields["Terminal"]) and String.trim(fields["Terminal"]) != "",
         {:ok, brief_text} <- read(brief, 1_048_576),
         {:ok, ticket_text} <- read(ticket, 1_048_576) do
      specs = specs(opts, ctx.repo, brief_text <> "\n" <> ticket_text)
      {:ok, ctx.data.question, [brief, ticket | specs]}
    else
      _ ->
        {:error, {:question_unavailable, "cannot verify build route, brief or ticket"}}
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

  def read_text(text, worktree, ticket) do
    if String.starts_with?(text, "/") and String.ends_with?(text, "/question.md"),
      do: question_file(text, worktree, ticket),
      else: {:ok, text}
  end

  defp question_file(path, worktree, ticket) do
    with true <- is_binary(worktree) and Path.type(worktree) == :absolute,
         build = Path.join([worktree, "builds", ticket]),
         true <- Path.join(build, "question.md") == path,
         true <- Enum.all?([worktree, Path.dirname(build), build], &directory?/1) do
      case read(path, @max_bytes) do
        {:ok, _} = result -> result
        _ -> {:error, "question file is unreadable, invalid or too long"}
      end
    else
      _ -> {:error, "question file does not match the recorded worktree"}
    end
  end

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
