defmodule RelexeProbe.MixProject do
  use Mix.Project

  def project do
    [
      app: :relexe_probe,
      version: "0.1.0",
      start_permanent: true,
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      deps: [{:relexe, path: "../..", runtime: false}],
      releases: [
        relexe_probe: [
          path: "_build/relexe fixture",
          reboot_system_after_config: System.get_env("RELEXE_TEST_REBOOT") == "1",
          include_executables_for: [:windows],
          steps: [:assemble, &Relexe.assemble/1],
          relexe: [
            commands:
              ~w(start start_iex service eval rpc remote restart stop pid version) ++
                custom_commands(),
            targets: [windows: [os: :windows, cpu: :x86_64]],
            env: [
              windows: [
                PROBE_VALUE: "default value",
                "show-env": [PROBE_VALUE: "command value"]
              ]
            ]
          ]
        ]
      ]
    ]
  end

  def application, do: [mod: {RelexeProbe, []}]

  defp custom_commands do
    [
      {"echo", help: "Echo an argument", eval: {RelexeProbe, :echo, [:text]}},
      {"nothing", help: "Exercise zero-arity MFA", eval: {RelexeProbe, :nothing, []}},
      {"show-env",
       help: "Inspect command-specific environment",
       eval: ~s|IO.puts(System.fetch_env!("PROBE_VALUE"))|},
      {"remote-echo", help: "Echo a remote argument", rpc: {RelexeProbe, :echo, [:text]}},
      {"tools",
       help: "Tool commands", commands: [{"probe", help: "Report OK", eval: ~s|IO.puts("OK")|}]}
    ]
  end
end
