defmodule Relexe.Utils do
  @moduledoc false

  def zig do
    executable = System.get_env("RELEXE_ZIG", "zig")

    System.find_executable(executable) ||
      Mix.raise("Relexe could not find Zig 0.9.1. Set RELEXE_ZIG to its executable path.")
  end

  @doc "Cast the value to a string, if it is not already one."
  @spec ensure_string(atom | String.t()) :: String.t()
  def ensure_string(atom) when is_atom(atom), do: Atom.to_string(atom)
  def ensure_string(string) when is_binary(string), do: string
end
