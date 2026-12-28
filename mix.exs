defmodule Foreman.MixProject do
  use Mix.Project

  def project do
    [
      app: :foreman,
      version: "0.1.0",
      elixir: "~> 1.19",
      deps: [{:yaml_elixir, "~> 2.12"}, {:jsv, "~> 0.29.1"}],
      start_permanent: Mix.env() == :prod,
      releases: [foreman: [rel_templates_path: "config/release"]],
      aliases: [
        precommit: [
          "format --check-formatted",
          "compile --warnings-as-errors --all-warnings",
          "foreman.factory.generate --check",
          "foreman.model.check",
          "test --warnings-as-errors"
        ]
      ]
    ]
  end

  def cli do
    [preferred_envs: [precommit: :test]]
  end

  def application do
    [mod: {Foreman.Application, []}, extra_applications: [:crypto]]
  end
end
