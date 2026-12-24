defmodule Relexe.Steps.ResolveERTS do
  @moduledoc false

  alias Burrito.Builder.{Context, Step}
  alias Burrito.Steps.Fetch
  alias Burrito.Util

  @behaviour Step

  @impl Step
  def execute(%Context{target: target} = context) do
    if match?({:precompiled, _}, target.erts_source) and
         target.os == Util.get_current_os() and target.cpu == Util.get_current_cpu() do
      %Context{context | target: %{target | erts_source: {:runtime, []}}}
    else
      Fetch.ResolveERTS.execute(context)
    end
  end
end
