defmodule Relexe do
  @moduledoc "README.md"
             |> File.read!()
             |> String.split("<!-- MDOC !-->")
             |> Enum.fetch!(1)

  alias Burrito.Builder.Log
  alias Burrito.Builder
  alias Burrito.Steps.Patch
  alias Relexe.Steps.Build.{PackAndBuild, CopyRelease, EnvVars}

  @spec assemble(Mix.Release.t()) :: Mix.Release.t()
  def assemble(%Mix.Release{options: options} = release) do
    pre_check(release)

    burrito_options = [
      phases: [
        patch: [Patch.CopyERTS, Patch.RecompileNIFs],
        build: [PackAndBuild, EnvVars, CopyRelease]
      ],
      extra_steps: options[:relexe][:extra_steps] || [],
      targets: options[:relexe][:targets] || []
    ]

    options =
      options
      |> Keyword.put(:burrito, burrito_options)
      |> Keyword.put(:quiet, true)

    release = %Mix.Release{release | options: options}

    Builder.build(release)
  end

  defp pre_check(release) do
    if System.find_executable("zig") == nil do
      Log.error(
        :build,
        "Relexe could not find Zig 0.9.1 on PATH"
      )

      exit(1)
    end

    # default_command
    if release.options[:relexe][:default_command] not in [nil, :start, :help] do
      Log.error(:build, "If set, default_command must be either :start or :help")
      exit(1)
    end
  end
end
