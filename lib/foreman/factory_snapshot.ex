defmodule Foreman.FactorySnapshot do
  @moduledoc false

  @pin_file "factory.pin"
  @checkout_env "FOREMAN_SKILLS_CHECKOUT"

  def with_pinned!(fun) do
    {pin, digest} = read_pin!()
    checkout = System.get_env(@checkout_env)

    if checkout in [nil, ""],
      do: raise(ArgumentError, "set #{@checkout_env} to a skills checkout containing #{pin}")

    factory = git!(checkout, pin, ["show", "#{pin}:factory/factory.yaml"])
    parser = git!(checkout, pin, ["show", "#{pin}:scripts/check_factory.py"])
    archive = git!(checkout, pin, ["archive", "--format=tar.gz", pin, "factory"])

    in_temp_dir(fn dir ->
      case :erl_tar.extract({:binary, archive}, [:compressed, {:cwd, String.to_charlist(dir)}]) do
        :ok ->
          :ok

        {:error, reason} ->
          raise ArgumentError, "cannot extract pinned factory: #{inspect(reason)}"
      end

      File.write!(Path.join(dir, "check_factory.py"), parser)
      File.write!(Path.join(dir, "factory/factory.yaml"), factory)

      fun.(%{
        dir: dir,
        factory: factory,
        parser: parser,
        pin: pin,
        digest: digest,
        checkout: checkout
      })
    end)
  end

  def live_digest(%{checkout: checkout}) do
    with {:ok, factory} <- File.read(Path.join(checkout, "factory/factory.yaml")) do
      {:ok, Base.encode16(:crypto.hash(:sha256, factory), case: :lower)}
    end
  end

  def check(%{dir: dir}) do
    System.cmd("python3", ["-I", Path.join(dir, "check_factory.py"), Path.join(dir, "factory")],
      stderr_to_stdout: true
    )
  end

  defp read_pin! do
    case @pin_file |> File.read!() |> String.split() do
      [pin, digest] ->
        if Regex.match?(~r/\A[0-9a-f]{40}\z/, pin) and Regex.match?(~r/\A[0-9a-f]{64}\z/, digest),
          do: {pin, digest},
          else: raise(ArgumentError, "#{@pin_file} must contain a full commit and SHA-256 digest")

      _ ->
        raise ArgumentError, "#{@pin_file} must contain a full commit and SHA-256 digest"
    end
  end

  defp git!(checkout, pin, args) do
    case System.cmd("git", ["--no-replace-objects", "-C", checkout | args],
           stderr_to_stdout: true
         ) do
      {result, 0} ->
        result

      {error, _} ->
        raise ArgumentError,
              "set #{@checkout_env} to a skills checkout containing #{pin}: #{String.trim(error)}"
    end
  end

  def in_temp_dir(fun) do
    template = Path.join(System.tmp_dir!(), "foreman-factory.XXXXXXXX")
    {path, 0} = System.cmd("mktemp", ["-d", template])
    dir = String.trim_trailing(path, "\n")

    try do
      fun.(dir)
    after
      File.rm_rf!(dir)
    end
  end
end
