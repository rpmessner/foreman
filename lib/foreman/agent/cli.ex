defmodule Foreman.Agent.CLI do
  @moduledoc false
  alias Foreman.Agent.Local

  def main(argv) do
    case run(argv, System.get_env("HC_TERMINAL_ID"), Local.namespace()) do
      {0, sentence} ->
        IO.puts(sentence)

      {status, sentence} ->
        IO.puts(:stderr, sentence)
        System.halt(status)
    end
  end

  def run(argv, terminal, namespace) do
    with {:ok, action} <- parse(argv),
         {:ok, sentence} <- Local.call(namespace, terminal, action) do
      {0, sentence}
    else
      {:error, sentence} -> {1, sentence}
    end
  end

  defp parse(["stage", path]) do
    if path != "" and not Regex.match?(~r{\A/|//|/\z|[[:cntrl:]]}, path) do
      {:ok, ["stage", path]}
    else
      {:error, "Use foreman stage followed by a stage path."}
    end
  end

  defp parse(["stage" | _]), do: {:error, "Use foreman stage followed by a stage path."}

  defp parse(["ask", "question" | args]) do
    switches = [title: :string, option: :keep, recommendation: :string, evidence: :keep]

    case OptionParser.parse(args, strict: switches) do
      {options, [prompt], []} when prompt != "" ->
        content = %{
          "title" => Keyword.get(options, :title, "Question"),
          "text" => prompt,
          "options" => Keyword.get_values(options, :option),
          "recommendation" => options[:recommendation],
          "evidence" => Keyword.get_values(options, :evidence)
        }

        {:ok, ["ask", "question", content]}

      _ ->
        {:error,
         "Use foreman ask question followed by a prompt and optional --title, --option, --recommendation or --evidence flags."}
    end
  end

  defp parse(["ask", "pictures", path]) do
    with {:ok, bytes} <- File.read(path),
         {:ok, content} when is_map(content) <- JSON.decode(bytes) do
      {:ok, ["ask", "pictures", content]}
    else
      _ ->
        {:error,
         "Give foreman ask pictures a readable JSON file containing your picture choices."}
    end
  end

  defp parse(["ask", "merge" | _]), do: {:error, "Only foreman can ask for merge approval."}
  defp parse(["ask" | _]), do: {:error, "Use foreman ask question or foreman ask pictures."}
  defp parse(["done", summary | _] = action) when summary != "", do: {:ok, action}

  defp parse(["done" | _]),
    do: {:error, "Use foreman done '<summary>' ['<check command>' ...]."}

  defp parse(["abort", reason]) do
    if String.trim(reason) == "",
      do: {:error, "Use foreman abort followed by one reason."},
      else: {:ok, ["abort", reason]}
  end

  defp parse(["abort" | _]), do: {:error, "Use foreman abort followed by one reason."}

  defp parse(["ask-lead", question]) do
    if String.trim(question) == "",
      do: parse(["ask-lead"]),
      else: {:ok, ["ask-lead", question]}
  end

  defp parse(["ask-lead" | _]), do: {:error, "Use foreman ask-lead followed by one question."}

  defp parse(["answer-child", id, answer]) do
    if String.trim(id) == "" or String.trim(answer) == "",
      do: parse(["answer-child"]),
      else: {:ok, ["answer-child", id, answer]}
  end

  defp parse(["answer-child" | _]),
    do: {:error, "Use foreman answer-child followed by the question ID and one answer."}

  defp parse(_), do: {:error, "Use stage, ask, ask-lead, answer-child, done or abort."}
end
