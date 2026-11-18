if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Segments do
    @moduledoc false
    # The :contained check's reading of `segments/1` (spec/02 §7.6, spec/04 §2): the
    # drawing a contained value hands a runtime is the drawing its socketless render
    # carries in markup, its stream element's token and, segment by segment in order, each
    # key, token and base64 bytes.

    alias Macaw.Component
    alias Macaw.Component.Conformance.{Html, Render}

    @doc false
    # The findings for a value: none for a component without segments/1; else a malformed
    # answer, an impure one, and every kind's socketless render whose stream element is
    # missing or carries another drawing.
    @spec findings(module(), [Component.kind()], Component.Context.t(), map(), term(), term()) ::
            [term()]
    def findings(module, kinds, context, settings, declarations, value) do
      case Component.segments(module, value) do
        :none ->
          []

        {:error, {:segments, faults}} ->
          [{:bad_segments, faults}]

        {:ok, drawing} ->
          impure =
            if Component.segments(module, value) == {:ok, drawing},
              do: [],
              else: [:impure_segments]

          impure ++
            Enum.flat_map(
              kinds,
              &carried(module, &1, context, settings, declarations, value, drawing)
            )
      end
    end

    defp carried(module, kind, context, settings, declarations, value, drawing) do
      {:ok, assigns} =
        Component.Assigns.new(
          context: context,
          settings: settings,
          declarations: declarations,
          drawn: :live,
          deliveries: %{},
          value: value,
          prepared: Render.prepared(module, settings, context)
        )

      streams =
        for element <- module |> Render.render(kind, assigns) |> Html.elements(),
            Html.attr(element, "data-mw-stream") == context.instance,
            do: element

      case streams do
        [stream] -> compare(stream, drawing)
        [] -> [{:no_stream, kind}]
        many -> [{:streams, kind, length(many)}]
      end
    end

    defp compare(stream, {token, segments}) do
      rendered = for %{tag: "i"} = entry <- Html.descendants(stream), do: entry
      keys = Enum.map(rendered, &Html.attr(&1, "data-k"))
      answered = Enum.map(segments, &elem(&1, 0))

      tokened =
        case Html.attr(stream, "data-mw-token") do
          ^token -> []
          other -> [{:stream_token, other, token}]
        end

      tokened ++
        if keys == answered,
          do: rendered |> Enum.zip(segments) |> Enum.flat_map(&segment/1),
          else: [{:stream_keys, keys, answered}]
    end

    # One segment as markup carries it: its token, and its bytes as padded base64.
    defp segment({entry, {key, token, bytes}}) do
      tokened =
        if Html.attr(entry, "data-t") == token, do: [], else: [{:stream_segment, key, :token}]

      carried =
        with base64 when is_binary(base64) <- Html.attr(entry, "data-c"),
             {:ok, decoded} <- Base.decode64(base64) do
          decoded == IO.iodata_to_binary(bytes)
        end

      tokened ++ if carried == true, do: [], else: [{:stream_segment, key, :bytes}]
    end
  end
end
