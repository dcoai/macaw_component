if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Prepared do
    @moduledoc false
    # The :prepared check (spec/04 §2, spec/02 §1.1): a component with prepare/2 answers
    # data for each fixture's settings, the same for equal inputs and under a context that
    # changes only fields that don't hold for a placement's life; and each kind renders in
    # live mode the same given `prepared: nil` as given that data, so a render builds the
    # data itself when no host prepared it. A component without prepare/2 passes with no
    # finding.

    alias Macaw.Component
    alias Macaw.Component.Conformance.Render

    @doc false
    @spec findings(module(), keyword()) :: [{{String.t(), atom() | nil, atom() | nil}, term()}]
    def findings(module, opts) do
      if Component.exported?(module, :prepare, 2) do
        {:ok, info} = Component.info(module)

        for fixture <- Keyword.fetch!(opts, :fixtures),
            {:ok, settings, declarations} <- [Render.setup(module, fixture)],
            finding <- fixture(module, info.kinds, fixture, settings, declarations, opts),
            do: finding
      else
        []
      end
    end

    defp fixture(module, kinds, fixture, settings, declarations, opts) do
      context = Render.context(opts, fixture)
      where = {fixture.name, nil, nil}

      case Component.prepare(module, settings, context) do
        {:error, faults} ->
          [{where, {:bad_prepare, faults}}]

        {:ok, data} = prepared ->
          again = Component.prepare(module, settings, Render.context(opts, fixture))
          impure = if again == prepared, do: [], else: [{where, :impure_prepare}]

          reads =
            for {field, value} <- probes(opts),
                Component.prepare(
                  module,
                  settings,
                  Render.context(opts, fixture, [{field, value}])
                ) !=
                  prepared,
                do: {where, {:prepare_reads, field}}

          assigns = Render.assigns(module, fixture, settings, declarations, context)

          differs =
            for kind <- kinds,
                Render.render(module, kind, %{assigns | prepared: data}) !=
                  Render.render(module, kind, %{assigns | prepared: nil}),
                do: {{fixture.name, kind, :live}, :prepared_differs}

          impure ++ reads ++ differs
      end
    end

    # A value for each field that changes from render to render (every field but
    # `Context.stable_fields/0`), other than the kit's default context holds.
    defp probes(opts) do
      [
        mode: :socketless,
        size: {320, 200},
        measured: true,
        ratio: 2,
        motion: :reduce,
        now: DateTime.add(Keyword.fetch!(opts, :now), 3600),
        link: &Macaw.Component.Conformance.Prepared.no_link/1,
        selection: [%{fields: ["mwselected"], value: "mwselected"}]
      ]
    end

    @doc false
    # The :prepared check's link builder: one that links nothing.
    @spec no_link(term()) :: nil
    def no_link(_event), do: nil
  end
end
