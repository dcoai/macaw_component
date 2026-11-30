defmodule Macaw.Component.MixProject do
  use Mix.Project

  @source_url "https://github.com/dcoai/macaw_component"
  @version "0.12.0"

  def project do
    [
      app: :macaw_component,
      version: @version,
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # A Hex package is built only from the clean, pushed release tag (dco-tek/macaw/macaw#190),
      # with ci/'s copies of the family's scripts current (#27): the drift check stops the
      # release on a copy that is edited, missing or behind, naming it. Path.expand, since
      # mix cmd runs without a shell and would never expand a bare ~.
      aliases: [
        "hex.publish": [
          "cmd elixir #{Path.expand("~/Projects/claude-tools/macaw_ci_drift.exs")} .",
          "cmd elixir ci/release_guard.exs #{@version}",
          "hex.publish"
        ]
      ],
      description:
        "Macaw's component contract: declarations, kinds, the context, rendering modes, drawn states and the component conformance kit.",
      source_url: @source_url,
      package: package(),
      docs: [
        main: "readme",
        extras: ["README.md", "CHANGELOG.md"],
        source_ref: "v#{@version}",
        logo: "brand/logo/macaw_scarlet.svg",
        assets: %{"brand/logo" => "brand/logo"}
      ]
    ]
  end

  def application, do: [extra_applications: [:logger]]

  # `test/support` holds the test components the contract and the kit are checked with.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Published on Hex from its public home, mirrored from GitLab (dco-tek/macaw/macaw#155).
  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "https://hexdocs.pm/macaw_component/changelog.html"
      },
      files: ~w(lib priv spec mix.exs README.md LICENSE CHANGELOG.md .formatter.exs)
    ]
  end

  defp deps do
    [
      # The package split (macaw#478, #107): what every package shares is macaw_base's, and
      # macaw_layers and macaw_data take it from there. All three by git until the family's
      # coordinated release; CI fetches them with the job's token (.gitlab-ci.yml).
      # Faults, names and the digest (spec/00 §2).
      {:macaw_base,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_base.git",
       ref: "3da126d35435f7a44625d5063780258964c8bec1"},
      # Themes, their roles and cues (spec/00 §2), on macaw_base (macaw_layers#69).
      {:macaw_layers,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_layers.git",
       ref: "4fe244fd89e825001786fc1ef31d84672c77156b"},
      # Parameters, schemas, deliveries and the interaction event (spec/00 §2): no color, a
      # column of colors :term (macaw_data#447), on macaw_base and macaw_units, without
      # layers or format (macaw_data#467, #469).
      {:macaw_data,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_data.git",
       ref: "6cd29cbce985d450be41d2a20265a05425fc27af"},
      # A slot's quantity (spec/01 §1.4): the quantities as meaning (macaw#478 step 4, #109).
      {:macaw_units,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_units.git",
       ref: "2ae8303da5545297c4af3cfee79cedf44f79a0a6"},
      # The viewer's locale and unit system in the render context (spec/02 §2): presentation
      # (macaw#478 step 5, #109).
      {:macaw_format,
       git: "git@gitlab.conet.yarina.org:dco-tek/macaw/macaw_format.git",
       ref: "83046860286b07a6d4d78ef47f13111a9f964383"},
      # The safe-markup protocol a render answers in (spec/00 §2); not Phoenix, not LiveView.
      {:phoenix_html, "~> 4.1"},
      # The conformance kit reads renders with it, and compiles only when it is present.
      {:lazy_html, "~> 0.1", optional: true},
      {:stream_data, "~> 1.1", only: :test},
      # Docs for Hex (macaw_compose#155); dev only.
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      # Spec, tests and code kept aligned (macaw_compose spec/00 §4.1); dev/test only.
      {:surfex, "~> 0.13.0", only: [:dev, :test], runtime: false}
    ]
  end
end
