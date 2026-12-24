defmodule Relexe.Steps.Build.PackAndBuild do
  @moduledoc """
  Build phase that generates `.zig` files from `EEx` templates using the release's config.
  """
  alias Burrito.Builder.Context
  alias Burrito.Builder.Log
  alias Burrito.Builder.Step
  alias Burrito.Builder.Target
  alias Relexe.Steps.Build.PackAndBuild.Commands
  alias Relexe.Steps.Build.PackAndBuild.Help

  require EEx

  @behaviour Step
  @source_dir Path.expand("../../..", __DIR__)

  @doc "`src/main.zig` EEx template"
  EEx.function_from_file(:def, :main_zig, "src/main.zig.eex", [:assigns])

  @impl Step
  def execute(%Context{} = context) do
    build_dir = context.work_dir <> "_relexe_zig"
    File.mkdir!(build_dir)
    File.cp_r!(Path.join(@source_dir, "src"), Path.join(build_dir, "src"))

    assigns = assigns(context)
    executable = assigns.release_name <> if(context.target.os == :windows, do: ".exe", else: "")
    output = Path.join(build_dir, executable)
    File.write!(Path.join(build_dir, "src/main.zig"), main_zig(assigns))

    File.write!(Path.join(build_dir, "options.zig"), """
    pub const RELEASE_NAME = #{zig_string(assigns.release_name)};
    pub const REBOOT_AFTER_CONFIG = #{assigns.reboot_after_config};
    """)

    triplet = Target.make_triplet(context.target)
    # Use the import libraries bundled with Zig on Windows hosts.
    triplet = if context.target.os == :windows, do: triplet <> "-gnu", else: triplet
    mode = if context.target.debug?, do: "Debug", else: "ReleaseSmall"

    args = [
      "build-exe",
      "src/main.zig",
      "-target",
      triplet,
      "-O",
      mode,
      "--pkg-begin",
      "build_options",
      "options.zig",
      "--pkg-end",
      "-femit-bin=#{output}"
    ]

    case System.cmd(Relexe.Utils.zig(), args, cd: build_dir, into: IO.stream()) do
      {_, 0} ->
        %Context{context | self_dir: build_dir}

      {_, status} ->
        Log.error(:step, "Zig exited with status #{status}")
        Mix.raise("Relexe build failed")
    end
  end

  defp assigns(%Context{} = context) do
    options = context.mix_release.options[:relexe] || []
    commands_spec = options[:commands] || Commands.default(context.target.os)
    release_name = Atom.to_string(context.mix_release.name)
    commands = Commands.parse(commands_spec, release_name, context.target.os)
    help = Help.generate(context, commands)

    %{
      commands: commands,
      help: help,
      default_command: options[:default_command] || :help,
      release_name: release_name,
      reboot_after_config:
        context.mix_release.options[:reboot_system_after_config] == true and
          context.mix_release.config_providers != []
    }
  end

  defp zig_command(%Commands.Command{name: name}) do
    [".{ .name = ", zig_string(name), ", .builtin = .", name, " },\n"]
  end

  defp zig_command(%Commands.CompoundCommand{name: "service"}) do
    ~S(.{ .name = "service", .builtin = .service },)
  end

  defp zig_command(%Commands.CompoundCommand{name: name, commands: commands}) do
    [
      ".{ .name = ",
      zig_string(name),
      ", .children = &.{",
      Enum.map(commands, &zig_command/1),
      "} },\n"
    ]
  end

  defp zig_command(%Commands.EvalCommand{name: name, expr: expr}),
    do: zig_expression(name, "eval", expr)

  defp zig_command(%Commands.RpcCommand{name: name, expr: expr}),
    do: zig_expression(name, "rpc", expr)

  defp zig_expression(name, kind, expression) when is_binary(expression) do
    [
      ".{ .name = ",
      zig_string(name),
      ", .kind = .",
      kind,
      ", .expression = ",
      zig_string(expression),
      " },\n"
    ]
  end

  defp zig_expression(name, kind, {module, function, prompts}) do
    [
      ".{ .name = ",
      zig_string(name),
      ", .kind = .",
      kind,
      ", .mfa = .{ .call = ",
      zig_string("#{module}.#{function}"),
      ", .prompts = &.{ ",
      Enum.intersperse(Enum.map(prompts, &zig_string/1), ", "),
      " } } },\n"
    ]
  end

  # Zig accepts byte escapes for any non-printable or non-ASCII byte.
  defp zig_string(value) do
    escaped =
      for <<byte <- to_string(value)>>, into: "" do
        case byte do
          ?" -> ~S(\")
          ?\\ -> ~S(\\)
          n when n in 32..126 -> <<n>>
          n -> "\\x" <> Base.encode16(<<n>>, case: :lower)
        end
      end

    ~s("#{escaped}")
  end
end
