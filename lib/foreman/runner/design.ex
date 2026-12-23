defmodule Foreman.Runner.Design do
  @moduledoc false
  alias Foreman.Runner.Commands

  @mockups "Design round: mockups only"
  @specified "Specified: the owner described the look"

  def mockups, do: @mockups

  def ticket(opts, repo, id) do
    with {:ok, %{"id" => ^id, "visual" => visual} = shown}
         when visual in ["no", "yes", "specified"] <-
           Commands.docket(opts, repo, ["show", id, "--json"]) do
      {:ok, shown}
    else
      _ -> {:error, "unverified visual change classification"}
    end
  end

  def visibility(%{"visual" => "no"}), do: %{visible: false}
  def visibility(%{"visual" => "specified"}), do: %{visible: true, specified: true}
  def visibility(%{"visual" => "yes"}), do: %{visible: true}

  def initial(opts, ctx) do
    with {:ok, shown} <- ticket(opts, ctx.repo, ctx.ticket),
         {:ok, line, facts} <- initial(opts, ctx, shown) do
      {:ok, line, facts, shown}
    end
  end

  defp initial(_opts, _ctx, %{"visual" => "no"}), do: {:ok, nil, %{visible: false}}

  defp initial(_opts, _ctx, %{"visual" => "specified", "visual_quote" => quote})
       when is_binary(quote) do
    if String.trim(quote) == "",
      do: {:error, "owner specification has no visual quote"},
      else: {:ok, @specified, %{visible: true, specified: true}}
  end

  defp initial(opts, ctx, %{"visual" => "yes", "labels" => labels}) when is_list(labels) do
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

  defp initial(_opts, _ctx, _shown), do: {:error, "incomplete visible ticket record"}

  def decision(opts, ctx) do
    with {:ok, current} <- current_questions(opts, ctx) do
      case current do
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

  def filing_args(opts, ctx) do
    with {:ok, %{"visual" => "yes", "labels" => labels}} <- ticket(opts, ctx.repo, ctx.ticket),
         true <- is_list(labels) and "design" in labels,
         {:ok, current} <- current_questions(opts, ctx) do
      case current do
        [] ->
          {:ok, []}

        [%{"status" => status}] when status in ["withdrawn", "absent"] ->
          {:ok, []}

        [%{"status" => "answered", "id" => id}] ->
          if question_id?(id) and answer(opts, ctx, id) == :revise,
            do: {:ok, ["--supersedes", id]},
            else: {:error, :unverified_design_revision}

        _ ->
          {:error, :unverified_question_target}
      end
    else
      _ -> {:error, :unverified_design_ticket}
    end
  end

  def confirmed_question?(opts, ctx, id) do
    with true <- question_id?(id),
         {:ok, [%{"id" => ^id, "status" => status}]} when status in ["open", "answered"] <-
           current_questions(opts, ctx),
         {:ok, %{"id" => ^id, "ticket" => ticket, "kind" => "design", "status" => status}}
         when ticket == ctx.ticket and status in ["open", "answered"] <-
           Commands.docket(opts, ctx.repo, ["question", "show", id, "--json"]) do
      true
    else
      _ -> false
    end
  end

  def writer(records) do
    Enum.find(records, fn row ->
      match?(
        %{
          "kind" => "agent",
          "worker" => "writer",
          "round" => n,
          "inputs" => ["design question" | _]
        }
        when is_integer(n) and n > 0,
        row
      )
    end)
  end

  def draft_status(records, path) do
    Enum.find_value(records, :writing, fn
      %{"kind" => "result", "worker" => "writer", "path" => ^path, "outcome" => outcome} ->
        case outcome do
          "design-filing" -> :filing
          "design-open:" <> id -> if question_id?(id), do: {:open, id}, else: :filing
          "design-retiring" -> :retiring
          "design-retired" -> :retired
          _ -> nil
        end

      _ ->
        nil
    end)
  end

  def question_id?(id), do: is_binary(id) and Regex.match?(~r/\A[\w][\w.-]*\z/, id)

  defp current_questions(opts, ctx) do
    with {:ok, questions} when is_list(questions) <-
           Commands.docket(opts, ctx.repo, ["question", "ls", "--json"]) do
      designs = Enum.filter(questions, &current_design?(&1, ctx.ticket))
      superseded = MapSet.new(designs, & &1["supersedes"])
      {:ok, Enum.reject(designs, &MapSet.member?(superseded, &1["id"]))}
    else
      _ -> {:error, :design_questions_unavailable}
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
