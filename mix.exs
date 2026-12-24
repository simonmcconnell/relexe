defmodule Relexe.MixProject do
  use Mix.Project

  @version File.read!("VERSION") |> String.trim()
  @source_url "https://github.com/simonmcconnell/relexe"

  def project do
    [
      app: :relexe,
      version: @version,
      elixir: "~> 1.13",
      deps: deps(),
      description: "Generate custom release executables (i.e. not scripts) with a CLI",
      package: [
        links: %{
          "GitHub" => @source_url,
          "Burrito" => "https://github.com/burrito-elixir/burrito"
        },
        licenses: ["MIT"]
      ],
      docs: [
        main: "relexe",
        source_url: @source_url,
        source_ref: "v#{@version}",
        extras: ["CHANGELOG.md"]
      ]
    ]
  end

  def application do
    [
      extra_applications: [:logger, :eex]
    ]
  end

  defp deps do
    [
      {:burrito,
       github: "burrito-elixir/burrito", ref: "8f25957ccb15073c876c1797a9315902effb05c5"},
      {:ex_doc, "~> 0.28", only: :dev, runtime: false}
    ]
  end
end
