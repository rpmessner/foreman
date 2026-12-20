import Config

if config_env() == :prod do
  skills = System.fetch_env!("FOREMAN_SKILLS_CHECKOUT") |> Path.expand()
  root = System.get_env("FOREMAN_DISCOVERY_ROOT", Path.join(System.user_home!(), "dev")) |> Path.expand()

  dispatch = System.get_env("FOREMAN_DISPATCH_DIR", Path.join(skills, "skills/dispatch/scripts")) |> Path.expand()

  config :foreman, :runner,
    skills_checkout: skills,
    cwd: root,
    discovery_root: root,
    dispatch: dispatch,
    input: :stdio
end
