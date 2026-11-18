if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Selection do
    @moduledoc false
    # The :selection check (spec/04 §2, spec/02 §2): a :pure component is handed the
    # selection in its context, so for each fixture and kind, in live mode, it renders under
    # one with text a person reads, the same twice, and under `selection: nil` as it does
    # in a context built without the field. A :contained component is handed the selection
    # through `bound/3`, which the :contained check reaches, and passes with no finding.

    alias Macaw.Component
    alias Macaw.Component.Conformance.{Html, Render}
    alias Macaw.Data.{Delivery, Table}

    # The field and value of the selection the kit makes when a fixture gives none and
    # binds no field whose first row holds a scalar: one no row holds.
    @placeholder "mwselected"

    @doc false
    @spec findings(module(), keyword()) :: [{{String.t(), atom(), :live}, term()}]
    def findings(module, opts) do
      {:ok, info} = Component.info(module)

      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, %{isolation: :pure} = declarations} <- [Render.setup(module, fixture)],
          selection = selection(fixture),
          kind <- info.kinds,
          draw = fn overrides ->
            context = Render.context(opts, fixture, overrides)
            assigns = Render.assigns(module, fixture, settings, declarations, context)
            Render.render(module, kind, assigns)
          end,
          reason <- rule(draw, selection),
          do: {{fixture.name, kind, :live}, reason}
    end

    defp rule(draw, selection) do
      probe = {:selection, selection}
      tree = draw.(selection: selection)
      blank = if Html.readable?(tree), do: [], else: [{:blank_under, probe}]
      unstable = if draw.(selection: selection) == tree, do: [], else: [{:unstable_under, probe}]

      none =
        if draw.(selection: nil) == draw.([]), do: [], else: [{:changed_under, {:selection, nil}}]

      blank ++ unstable ++ none
    end

    # The fixture's selection, else one over the first field it binds (slots and roles in
    # name order) holding that field's value in the slot's first row, so the selected path
    # is drawn; else one no row holds.
    defp selection(%{selection: [_ | _] = selection}), do: selection

    defp selection(fixture) do
      bound =
        for {slot, roles} <- Enum.sort(fixture.bindings),
            {_role, fields} <- Enum.sort(roles),
            field <- List.wrap(fields),
            do: {slot, field}

      case bound do
        [{slot, field} | _] -> [%{fields: [field], value: first(fixture.deliveries[slot], field)}]
        [] -> [%{fields: [@placeholder], value: @placeholder}]
      end
    end

    defp first(%Delivery{} = delivery, field) do
      with {:ok, [row | _]} <- Delivery.named_rows(delivery),
           value when is_binary(value) or is_number(value) or is_boolean(value) <-
             Table.get(row, field) do
        value
      else
        _ -> @placeholder
      end
    end

    defp first(_none, _field), do: @placeholder
  end
end
