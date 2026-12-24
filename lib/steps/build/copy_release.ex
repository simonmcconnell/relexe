defmodule Relexe.Steps.Build.CopyRelease do
  alias Burrito.Builder.{Context, Step}

  @behaviour Step

  @impl Step
  def execute(%Context{} = context) do
    release = context.mix_release
    name = Atom.to_string(release.name)
    executable = if context.target.os == :windows, do: name <> ".exe", else: name
    compiled = Path.join(context.self_dir, executable)
    staged = Path.join([context.work_dir, "bin", executable])

    File.mkdir_p!(Path.dirname(staged))
    File.cp!(compiled, staged)
    File.chmod!(staged, 0o755)

    if match?({:runtime, _}, context.target.erts_source) do
      File.cp!(staged, Path.join([release.path, "bin", executable]))

      version_dir = Path.join([context.work_dir, "releases", release.version])

      for name <- File.ls!(version_dir), name == ".env" or String.starts_with?(name, ".env.") do
        File.cp!(Path.join(version_dir, name), Path.join(release.version_path, name))
      end
    end

    unless release.options[:relexe][:no_clean], do: File.rm_rf!(context.self_dir)

    output = Path.expand(Path.join("relexe_out", Atom.to_string(context.target.alias)))
    File.mkdir_p!(Path.dirname(output))
    File.cp_r!(context.work_dir, output)
    IO.puts("Relexe delivered #{Path.join([output, "bin", executable])}")

    context
  end
end
