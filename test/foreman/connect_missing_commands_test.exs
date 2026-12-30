defmodule Foreman.ConnectMissingCommandsTest do
  use ExUnit.Case, async: true

  alias Foreman.Connect.MissingCommands

  test "only the trailing missing lines supply exact JSON command strings" do
    commands = ["  task install && printf 'a, b'  ", "echo \"ready\"\nprintf 'next'", "true"]
    suffix = Enum.map_join(commands, "\n", &("missing: " <> JSON.encode!(&1)))
    prose = "Do not run this prose.\nmissing: \"not a command in the suffix\"\nStill prose."
    assert read(prose <> "\n" <> suffix) == {:ok, commands}
  end

  test "reads the old Rust debug set without splitting commas or altering quoting" do
    message =
      ~S(Required after-merge commands not reported: {"echo \"a, b\"", "printf '%s' '\\u{1b}'", "echo \u{1b}"}.)

    assert read(message) == {:ok, [~s(echo "a, b"), ~S(printf '%s' '\u{1b}'), "echo \e"]}
  end

  test "rejects malformed or unsafe lists as a whole and ignores other refusal codes" do
    for message <- [
          "Docket did not approve this head.",
          ~S(missing: ""),
          ~S(missing: "echo\u0000"),
          "missing: \"true\"\nmissing: [\"false\"]",
          "missing: \"true\"\nnot a suffix",
          ~S(Required after-merge commands not reported: {"true"}; false.),
          ~S(Required after-merge commands not reported: {"true", "\u{d800}"}.),
          ~S(Required after-merge commands not reported: {}.)
        ] do
      assert read(message) == :error
    end

    assert MissingCommands.read(%{"code" => "out_of_date", "message" => ~s(missing: "true")}) ==
             :error
  end

  defp read(message), do: MissingCommands.read(%{"code" => "not_allowed", "message" => message})
end
