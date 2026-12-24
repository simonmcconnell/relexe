defmodule RelexeProbe do
  use Application

  @impl Application
  def start(_type, _args) do
    Application.put_env(:relexe_probe, :boot_id, System.system_time(:microsecond))
    Supervisor.start_link([], strategy: :one_for_one)
  end

  def echo(text), do: IO.puts(Base.encode64(text))
  def nothing, do: IO.puts("no arguments")
end
