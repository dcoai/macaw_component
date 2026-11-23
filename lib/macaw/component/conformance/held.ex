if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Held do
    @moduledoc false
    # The :held check (spec/04 §2, spec/02 §1.2): each kind renders in live mode the same
    # bytes given held parts as given `held: nil`. The held parts are the render's own
    # keyed rows that have a version (all of them, then every other one), and entries a
    # render must ignore: those versions under a foreign scope, and the render's scope with
    # a `nil` version, each holding markup that shows if it is taken. A render that isn't
    # keyed is handed a foreign entry alone. It rests on the keyed render's own property:
    # equal `{scope, version}`, equal markup (spec/02 §1.2).

    alias Macaw.Component
    alias Macaw.Component.Conformance.Render

    # Markup a render shows only by taking an entry it must ignore.
    @foreign "<i data-mw-held=\"foreign\"></i>"

    @doc false
    @spec findings(module(), keyword()) :: [{{String.t(), atom(), :live}, :held_differs}]
    def findings(module, opts) do
      {:ok, info} = Component.info(module)

      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, declarations} <- [Render.setup(module, fixture)],
          context = Render.context(opts, fixture),
          assigns = Render.assigns(module, fixture, settings, declarations, context),
          kind <- info.kinds,
          differs?(module, kind, assigns),
          do: {{fixture.name, kind, :live}, :held_differs}
    end

    defp differs?(module, kind, assigns) do
      drawn = module.render(kind, %{assigns | held: nil})
      bytes = flat(drawn)

      Enum.any?(probes(drawn), fn held ->
        module.render(kind, %{assigns | held: held}) |> flat() != bytes
      end)
    end

    # The held parts handed to a render: its own versioned rows, all and every other one,
    # each with the entries it must ignore beside them.
    defp probes(%{scope: scope, rows: rows}) when is_list(rows) do
      versioned = for {_key, version, markup} <- rows, version != nil, do: {version, markup}
      ignored = ignored(scope, versioned)
      own = Map.new(versioned, fn {version, markup} -> {{scope, version}, markup} end)

      alternate =
        versioned
        |> Enum.take_every(2)
        |> Map.new(fn {version, markup} -> {{scope, version}, markup} end)

      [ignored, Map.merge(ignored, own), Map.merge(ignored, alternate)]
    end

    defp probes(_render), do: [%{{{:mw_foreign, nil}, :mw_foreign} => @foreign}]

    # Every version under a scope no render has, and the render's scope with no version.
    defp ignored(scope, versioned) do
      versioned
      |> Map.new(fn {version, _markup} -> {{{:mw_foreign, scope}, version}, @foreign} end)
      |> Map.put({scope, nil}, @foreign)
    end

    defp flat(render), do: render |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
  end
end
