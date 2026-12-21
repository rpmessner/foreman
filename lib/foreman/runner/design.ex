defmodule Foreman.Runner.Design do
  @moduledoc false
  alias Foreman.Runner.Commands

  @mockups "Design round: mockups only"
  @specified "Specified: the owner described the look"

  def mockups, do: @mockups

  def initial(_opts, %{record: %{ticket: %{"visual" => "specified", "visual_quote" => quote}}})
      when is_binary(quote) and quote != "",
      do: {:ok, @specified, %{visible: true, specified: true}}

  def initial(opts, %{record: %{ticket: %{"visual" => "yes", "labels" => labels}}} = ctx)
      when is_list(labels) do
    if "design" in labels do
      case decision(opts, ctx) do
        {:picked, line} -> {:ok, line, %{visible: true, picked: true}}
        status when status in [:none, :revise] -> {:ok, @mockups, %{visible: true}}
        _ -> {:error, "design question is open or its current status is unverified"}
      end
    else
      {:error, "visible ticket has neither a design label nor an owner specification"}
    end
  end

  def initial(_opts, %{record: %{ticket: %{"visual" => visual}}}) when visual != "no",
    do: {:error, "unverified visual change classification"}

  def initial(_opts, _ctx), do: {:ok, nil, %{visible: false}}

  def decision(opts, ctx) do
    with {:ok, questions} when is_list(questions) <-
           Commands.docket(opts, ctx.repo, ["question", "ls", "--json"]) do
      designs = Enum.filter(questions, &current_design?(&1, ctx.ticket))
      superseded = MapSet.new(designs, & &1["supersedes"])

      case Enum.reject(designs, &MapSet.member?(superseded, &1["id"])) do
        [] -> :none
        [%{"status" => "answered", "id" => id}] when is_binary(id) -> answer(opts, ctx, id)
        [%{"status" => status}] when status in ["open", "set_aside", "needs_evidence"] -> :open
        [%{"status" => status}] when status in ["withdrawn", "absent"] -> :none
        _ -> :unknown
      end
    else
      _ -> :unknown
    end
  end

  defp current_design?(%{"kind" => "design", "ticket" => ticket}, ticket), do: true

  defp current_design?(_, _), do: false

  defp answer(opts, ctx, id) do
    with {:ok, %{"id" => ^id, "ticket" => ticket, "kind" => "design", "status" => "answered"} = q}
         when ticket == ctx.ticket <-
           Commands.docket(opts, ctx.repo, ["question", "show", id, "--json"]) do
      case q do
        %{
          "design_approved" => true,
          "proposal" => proposal,
          "approved_option" => option,
          "answer" => %{"pick" => [option]}
        }
        when is_binary(proposal) and is_binary(option) ->
          if Regex.match?(~r/\A[\w][\w.-]*\z/, id) and
               Regex.match?(~r/\A[0-9a-f]{64}\z/, proposal) and
               Regex.match?(~r/\A\S(?:[^\r\n]*\S)?\z/, option),
             do: {:picked, "#{ticket} #{id} #{proposal} #{option}"},
             else: :unknown

        %{
          "design_approved" => false,
          "approved_option" => nil,
          "answer" => %{"pick" => [option]},
          "design_options" => options
        }
        when is_map(options) ->
          if options[option] == %{}, do: :revise, else: :unknown

        _ ->
          :unknown
      end
    else
      _ -> :unknown
    end
  end

  def captures(ctx) do
    with "/" <> _ = tree <- get_in(ctx.record, [:fields, "Worktree"]),
         true <- Path.expand(tree) == tree,
         root = Path.join([tree, ".pi", "design", ctx.ticket]),
         true <-
           Enum.all?([tree, Path.join(tree, ".pi"), Path.dirname(root), root], &directory?/1),
         {:ok, options} <- File.ls(root) do
      for option <- Enum.sort(options),
          name?(option),
          dir = Path.join(root, option),
          directory?(dir),
          {:ok, files} <- [File.ls(dir)],
          file <- Enum.sort(files),
          name?(file) and Path.extname(file) == ".png",
          path = Path.join(dir, file),
          match?({:ok, %{type: :regular, size: size}} when size > 0, File.lstat(path)),
          do: path
    else
      _ -> []
    end
  end

  def current_captures(ctx, pack, captures) do
    with {:ok, %{type: :regular}} <- File.lstat(pack) do
      if get_in(ctx.record, [:fields, "Round HEAD"]) do
        brief = get_in(ctx.record, [:fields, "Brief"])

        with true <- is_binary(brief),
             path = Path.join(Foreman.Runner.Packet.dir(ctx), Path.basename(brief)),
             {:ok, %{type: :regular, mtime: start}} <- File.lstat(path, time: :posix),
             true <-
               Enum.all?([pack | captures], fn path ->
                 match?(
                   {:ok, %{type: :regular, mtime: time}} when time > start,
                   File.lstat(path, time: :posix)
                 )
               end) do
          :ok
        else
          _ -> :awaiting_current_captures
        end
      else
        :ok
      end
    end
  end

  def verify_pins(
        ticket,
        %{
          agent: %{
            "inputs" => ["mockup images", _report, _loop, _pack, tree, _terminal | captures]
          }
        } = result
      )
      when is_binary(tree) do
    urls = String.split(result.text, ~r/\r?\n/, trim: true)
    root = Path.join([tree, ".pi", "design"])
    expected = for path <- captures, is_binary(path), do: Path.relative_to(path, root)

    pins =
      Enum.map(urls, fn line ->
        Regex.run(
          ~r|\AImage: https://github\.com/([\w.-]+/[\w.-]+)/blob/([a-f0-9]{40})/([\w.-]+/[\w.-]+/[\w.-]+\.png)\?raw=true\z|,
          line,
          capture: :all_but_first
        )
      end)

    case pins do
      [[repo, sha, _] | _] ->
        actual =
          for [^repo, ^sha, path] <- pins, String.starts_with?(path, ticket <> "/"), do: path

        if length(actual) == length(pins) and length(expected) == length(captures) and
             Enum.sort(actual) == Enum.sort(expected),
           do: :ok,
           else: {:error, :inconsistent_pins}

      _ ->
        {:error, :missing_pins}
    end
  end

  def verify_pins(_ticket, _result), do: {:error, :missing_images_inputs}

  defp directory?(path), do: match?({:ok, %{type: :directory}}, File.lstat(path))
  defp name?(name), do: Regex.match?(~r/\A[a-zA-Z0-9][a-zA-Z0-9_.-]*\z/, name)

  def verify_fills(_text, nil), do: :ok

  def verify_fills(text, line) do
    designs = Regex.scan(~r/^## Design\r?\n(.*?)(?=^## |\z)/ms, text, capture: :all_but_first)

    if Enum.map(designs, fn [body] -> String.trim(body) end) == [line],
      do: :ok,
      else: {:error, {:agent_failed, "brief Design must match the current docket decision"}}
  end
end
