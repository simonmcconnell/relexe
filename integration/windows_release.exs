ExUnit.start(trace: true)

defmodule Relexe.WindowsReleaseTest do
  use ExUnit.Case, async: false

  setup_all do
    root = Path.expand(System.fetch_env!("RELEXE_TEST_RELEASE"))
    exe = Path.join([root, "bin", "relexe_probe.exe"])
    batch = Path.join([root, "bin", "relexe_probe.bat"])

    bundled = Path.expand("relexe_out/windows/bin/relexe_probe.exe")
    assert File.regular?(exe)
    assert File.read!(exe) == File.read!(bundled)
    assert File.regular?(batch)
    assert File.regular?(Path.join(root, "releases/0.1.0/env.bat"))
    %{exe: exe, batch: batch, root: root}
  end

  test "help, version, invalid input and configuration", %{exe: exe, batch: batch} do
    assert {help, 0} = run(exe, [])
    assert help =~ "relexe_probe.exe"
    assert help =~ "start_iex"
    assert help =~ "remote"
    assert {"relexe_probe 0.1.0", 0} = run(exe, ["version"])
    assert {"relexe_probe 0.1.0", 0} = batch(batch, "version")

    assert {"version override 0.1.0", 0} =
             run(exe, ["version"], [{"RELEASE_NAME", "version override"}])

    assert {error, 1} = run(exe, ["unknown"])
    assert error =~ "Unknown command"
    assert {error, 1} = run(exe, ["version"], [{"RELEASE_MODE", "invalid"}])
    assert error =~ "Expected RELEASE_MODE"
    assert {error, 1} = run(exe, ["version"], [{"RELEASE_DISTRIBUTION", "invalid"}])
    assert error =~ "Expected RELEASE_DISTRIBUTION"
  end

  test "eval honors runtime configuration, local vm.args and process exit codes", %{
    exe: exe,
    batch: batch,
    root: root
  } do
    expression = ~s|IO.puts(Application.get_env(:relexe_probe, :value))|
    assert {"default value", 0} = run(exe, ["eval", expression])
    assert {"batch value", 0} = batch(batch, ~s|eval "#{expression}"|)

    assert {"start_vm", 0} =
             run(exe, ["eval", ~s|IO.puts(Application.fetch_env!(:kernel, :relexe_probe_vm))|])

    assert {"", 37} = run(exe, ["eval", "System.halt(37)"])
    assert {"", 256} = run(exe, ["eval", "System.halt(256)"])

    assert {"2", 0} =
             run(exe, ["eval", "IO.puts(:erlang.system_info(:dirty_cpu_schedulers))"], [
               {"ELIXIR_ERL_OPTIONS", "+SDcpu 2 +SDio 2"}
             ])

    reboot? = System.get_env("RELEXE_TEST_REBOOT") == "1"
    assert File.read!(Path.join(root, "releases/0.1.0/sys.config")) =~ "RUNTIME_CONFIG=#{reboot?}"

    if reboot? do
      assert [_ | _] = Path.wildcard(Path.join(root, "tmp/*.runtime.config"))
    end

    assert {"some argument", 0} =
             run(exe, ["eval", "IO.puts(hd(System.argv()))", "some argument"])
  end

  test "custom and grouped commands preserve literal argument data", %{exe: exe} do
    value = ~S<a "quote" \ #{a} & | ! % ^> <> " café"
    assert {encoded, 0} = run(exe, ["echo", value])
    assert encoded == Base.encode64(value)
    prompt = launch(exe, ["echo"], [])
    assert Port.command(prompt, "\r\n")
    assert String.trim(await_output(prompt)) == "text:"
    assert {"no arguments", 0} = run(exe, ["nothing"])
    assert {"command value", 0} = run(exe, ["show-env"])
    assert {"OK", 0} = run(exe, ["tools", "probe"])
  end

  test "start_iex runs an IEx startup script", %{exe: exe} do
    {name, environment} = unique_env()
    script = Path.join(System.tmp_dir!(), "#{name}.iex.exs")
    File.write!(script, ~s|IO.puts("RELEXE_IEX_READY"); System.halt(0)|)
    on_exit(fn -> File.rm(script) end)
    port = launch(exe, ["start_iex", "--dot-iex", script], environment)
    assert await_output(port) =~ "RELEXE_IEX_READY"
  end

  test "start, pid, rpc, remote, restart and stop", %{exe: exe} do
    {name, environment} = unique_env()
    port = launch(exe, ["start"], environment)

    try do
      first_boot = await_boot(exe, environment, nil)
      assert_pid(await_pid(exe, environment))
      assert {"true", 0} = run(exe, ["rpc", "IO.puts(Node.alive?())"], environment)
      value = ~S<rpc "quote" #{again}> <> " café"
      assert {encoded, 0} = run(exe, ["remote-echo", value], environment)
      assert encoded == Base.encode64(value)
      assert_remote_shell(exe, environment)

      remote_vm = Path.join(System.tmp_dir!(), "#{name}.args")
      File.write!(remote_vm, "+S 2:2\n-args_file missing-#{name}.args\n")
      on_exit(fn -> File.rm(remote_vm) end)

      remote_args_env = [{"RELEASE_REMOTE_VM_ARGS", remote_vm} | environment]

      for command <- ["pid", "remote"] do
        assert {_output, code} = run(exe, [command], remote_args_env)
        assert code != 0
      end

      assert {_, 0} = run(exe, ["restart"], environment)
      assert await_boot(exe, environment, first_boot) != first_boot
      assert_pid(await_pid(exe, environment))
      assert {_, 0} = run(exe, ["stop"], environment)
      assert_receive {^port, {:exit_status, 0}}, 20_000
    after
      run(exe, ["stop"], environment)
    end
  end

  @tag :service
  test "Windows service registration, boot, stop and removal", %{exe: exe} do
    {_name, environment} = unique_env()

    assert {error, 1} =
             run(exe, ["service", "add"], [
               {"RELEASE_DISTRIBUTION", "none"} | environment
             ])

    assert error =~ "RELEASE_DISTRIBUTION"

    {name, environment} = unique_env()
    service_name = "#{name}_#{name}"
    assert {_, 1060} = run("sc.exe", ["query", service_name])

    try do
      assert {_, 0} = run(exe, ["service", "add"], environment)
      assert {_, 0} = run("sc.exe", ["query", service_name])
      assert {_, 0} = run(exe, ["service", "start"], environment)
      assert_pid(await_pid(exe, environment))
      assert {_, 0} = run(exe, ["service", "stop"], environment)
      assert {_, 0} = run(exe, ["service", "remove"], environment)
      assert {_, 1060} = run("sc.exe", ["query", service_name])
    after
      run(exe, ["service", "stop"], environment)
      run(exe, ["service", "remove"], environment)
    end
  end

  defp unique_env do
    name = "relexe_test_" <> Base.encode16(:crypto.strong_rand_bytes(4), case: :lower)
    {name, [{"RELEASE_NAME", name}, {"RELEASE_NODE", name}]}
  end

  defp await_pid(exe, environment, attempts \\ 12)
  defp await_pid(_exe, _environment, 0), do: flunk("release did not become reachable")

  defp await_pid(exe, environment, attempts) do
    case run(exe, ["pid"], environment) do
      {pid, 0} ->
        pid

      {_, _} ->
        Process.sleep(500)
        await_pid(exe, environment, attempts - 1)
    end
  end

  defp await_boot(exe, environment, previous, attempts \\ 12)
  defp await_boot(_exe, _environment, _previous, 0), do: flunk("release did not complete boot")

  defp await_boot(exe, environment, previous, attempts) do
    case run(exe, ["rpc", "IO.puts(Application.get_env(:relexe_probe, :boot_id))"], environment) do
      {id, 0} when id != "" and id != previous ->
        id

      _ ->
        Process.sleep(500)
        await_boot(exe, environment, previous, attempts - 1)
    end
  end

  defp assert_remote_shell(exe, environment) do
    port = launch(exe, ["remote"], environment)
    script = ~s|IO.puts("RELEXE_REMOTE_" <> "READY:" <> Atom.to_string(node()))|
    {_, node} = List.keyfind!(environment, "RELEASE_NODE", 0)
    expected = "RELEXE_REMOTE_READY:" <> node <> "@"

    try do
      assert Port.command(port, script <> "\r\n")
      await_remote_output(port, expected, "")
    after
      case Port.info(port, :os_pid) do
        {:os_pid, pid} ->
          # The test runner has no interactive console to send Ctrl+C.
          run("taskkill.exe", ["/pid", Integer.to_string(pid), "/t", "/f"])

        nil ->
          :ok
      end
    end
  end

  defp await_remote_output(port, expected, output) do
    if output =~ expected do
      :ok
    else
      receive do
        {^port, {:data, data}} -> await_remote_output(port, expected, output <> data)
        {^port, {:exit_status, code}} -> flunk("remote shell exited with #{code}: #{output}")
      after
        10_000 -> flunk("remote shell did not respond: #{output}")
      end
    end
  end

  defp await_output(port, output \\ "") do
    receive do
      {^port, {:data, data}} -> await_output(port, output <> data)
      {^port, {:exit_status, 0}} -> output
      {^port, {:exit_status, code}} -> flunk("launcher exited with #{code}: #{output}")
    after
      10_000 -> flunk("launcher did not finish: #{output}")
    end
  end

  defp assert_pid(pid) do
    assert {number, ""} = Integer.parse(pid)
    assert number > 0
  end

  defp launch(exe, args, env) do
    Port.open({:spawn_executable, to_charlist(exe)}, [
      :binary,
      :exit_status,
      :stderr_to_stdout,
      {:args, Enum.map(args, &to_charlist/1)},
      {:env, Enum.map(env, fn {key, value} -> {to_charlist(key), to_charlist(value)} end)}
    ])
  end

  defp run(exe, args, env \\ []) do
    {output, code} = System.cmd(exe, args, stderr_to_stdout: true, env: env)
    {String.trim(output), code}
  end

  defp batch(path, args) do
    # cmd.exe uses the first and last quote to delimit its /s /c command string.
    {output, code} = System.shell(~s|""#{path}" #{args}"|, stderr_to_stdout: true)
    {String.trim(output), code}
  end
end
