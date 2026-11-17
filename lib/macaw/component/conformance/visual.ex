if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Visual do
    @moduledoc false
    # The visual check set (spec/04 §4), for components that draw data: the drawing is a
    # named, described image with a table beside it, one tab stop, a drawn token that
    # follows the data, and SVG, never canvas, outside live mode. An inline component
    # (spec/02 §5.1) carries its data in its image's summary instead of a table, and is no
    # tab stop: `:table` and `:tab_stop` ask it for phrasing content with no interactive
    # descendant, in every mode.

    alias Macaw.Component.Conformance.{Html, Render}
    alias Macaw.Component.Mode

    @checks [:image, :table, :tab_stop, :token, :svg]

    # HTML's phrasing elements (an inline component's render holds no other HTML element),
    # with the elements only phrasing parents hold: a picture's or a medium's sources, a
    # ruby's text, a select's options.
    @phrasing ~w(a abbr area audio b bdi bdo br button canvas cite code data datalist del dfn
                 em embed i iframe img input ins kbd label link map mark math meta meter
                 noscript object output picture progress q ruby s samp script select slot
                 small span strong sub sup svg template textarea time u var video wbr
                 source track rt rp option optgroup param)

    # Elements that are interactive content whatever their attributes, and the widget roles.
    @interactive ~w(button select textarea details summary label iframe embed)
    @widget_roles ~w(button link checkbox radio switch tab menuitem menuitemcheckbox
                     menuitemradio option slider spinbutton textbox searchbox combobox
                     scrollbar gridcell treeitem)

    @doc false
    @spec checks() :: [atom(), ...]
    def checks, do: @checks

    @doc false
    @spec run(atom(), module(), keyword()) :: [{{String.t(), atom() | nil, atom() | nil}, term()}]
    def run(:image, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:live]),
          all = Html.elements(tree),
          reason <- image_rule(all),
          do: {where, reason}
    end

    def run(:table, module, opts) do
      if inline?(module) do
        for {where, tree} <- Render.each(module, opts, Mode.all()),
            element <- Html.elements(tree),
            block?(element),
            do: {where, {:block_element, Html.describe(element)}}
      else
        for {where, tree} <- Render.each(module, opts, [:live]),
            all = Html.elements(tree),
            reason <- table_rule(all),
            do: {where, reason}
      end
    end

    def run(:tab_stop, module, opts) do
      if inline?(module) do
        for {where, tree} <- Render.each(module, opts, Mode.all()),
            element <- Html.elements(tree),
            interactive?(element),
            do: {where, {:interactive, Html.describe(element)}}
      else
        for {where, tree} <- Render.each(module, opts, [:live]),
            stops = tree |> Html.elements() |> Enum.count(&Html.tabbable?/1),
            stops != 1,
            do: {where, {:tab_stops, stops}}
      end
    end

    def run(:token, module, opts) do
      renders = Render.each(module, opts, [:live, :socketless])
      again = Map.new(Render.each(module, opts, [:live, :socketless]))
      tokens = Map.new(renders, fn {where, tree} -> {where, tokens(tree)} end)

      missing =
        for {where, tree} <- renders,
            image <- images(Html.elements(tree)),
            Html.attr(image, "data-mw-token") == nil,
            do: {where, {:no_token, Html.describe(image)}}

      unstable =
        for {where, _tree} <- renders,
            Map.fetch!(tokens, where) != tokens(Map.fetch!(again, where)),
            do: {where, :unstable_token}

      missing ++ unstable ++ followed(module, opts, tokens)
    end

    def run(:svg, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:socketless, :neutral, :print]),
          all = Html.elements(tree),
          reason <- svg_rule(all),
          do: {where, reason}
    end

    defp images(all), do: Enum.filter(all, &(Html.attr(&1, "role") == "img"))

    defp inline?(module) do
      {:ok, info} = Macaw.Component.info(module)
      info.inline
    end

    # An HTML element that is no phrasing content; an element inside an <svg> or a <math>
    # is that vocabulary's own.
    defp block?(%{tag: tag, ancestors: ancestors}),
      do: tag not in @phrasing and "svg" not in ancestors and "math" not in ancestors

    # A tab stop, or interactive content (spec/02 §5.1): focusable or operable by itself.
    defp interactive?(%{tag: tag, attrs: attrs} = element) do
      Html.tabbable?(element) or tag in @interactive or
        (tag == "a" and Map.has_key?(attrs, "href")) or
        (tag == "input" and Map.get(attrs, "type") != "hidden") or
        (tag in ["audio", "video"] and Map.has_key?(attrs, "controls")) or
        (tag == "img" and Map.has_key?(attrs, "usemap")) or
        Map.has_key?(attrs, "tabindex") or Map.has_key?(attrs, "contenteditable") or
        Map.get(attrs, "role") in @widget_roles
    end

    defp image_rule(all) do
      case images(all) do
        [] ->
          [:no_image]

        images ->
          Enum.flat_map(images, fn image ->
            d = Html.describe(image)
            named = if Html.named?(image, all), do: [], else: [{:unnamed, d}]
            described = if described?(image, all), do: [], else: [{:undescribed, d}]
            named ++ described
          end)
      end
    end

    defp described?(image, all) do
      by_reference =
        case Html.attr(image, "aria-describedby") do
          nil ->
            false

          ids ->
            ids
            |> String.split()
            |> Enum.all?(fn id ->
              Enum.any?(all, &(Html.attr(&1, "id") == id and Html.text(&1) != ""))
            end)
        end

      desc =
        Enum.any?(image.children, fn node ->
          match?({"desc", _, _}, node) and Html.text([node]) != ""
        end)

      by_reference or desc
    end

    defp table_rule(all) do
      case Enum.filter(all, &(&1.tag == "table")) do
        [] ->
          [:no_table]

        tables ->
          Enum.flat_map(tables, fn table ->
            d = Html.describe(table)
            inside = Html.descendants(table)

            named? =
              Html.present?(Html.attr(table, "aria-label")) or
                Html.present?(Html.attr(table, "aria-labelledby")) or
                Enum.any?(inside, &(&1.tag == "caption" and Html.text(&1) != ""))

            headers = Enum.filter(inside, &(&1.tag == "th"))
            named = if named?, do: [], else: [{:unnamed_table, d}]
            any = if headers == [], do: [{:no_headers, d}], else: []

            scoped =
              for th <- headers,
                  not Html.present?(Html.attr(th, "scope")),
                  do: {:unscoped_header, Html.describe(th)}

            named ++ any ++ scoped
          end)
      end
    end

    defp tokens(tree),
      do: for(image <- images(Html.elements(tree)), do: Html.attr(image, "data-mw-token"))

    # Two fixtures with equal settings and different deliveries must carry different tokens.
    defp followed(module, opts, tokens) do
      fixtures = Keyword.fetch!(opts, :fixtures)

      pairs =
        for {a, i} <- Enum.with_index(fixtures),
            {b, j} <- Enum.with_index(fixtures),
            i < j,
            a.settings == b.settings,
            a.deliveries != b.deliveries,
            do: {a, b}

      {:ok, info} = Macaw.Component.info(module)

      case pairs do
        [] ->
          [{{hd(fixtures).name, nil, nil}, {:no_probe, :token}}]

        pairs ->
          for {a, b} <- pairs,
              kind <- info.kinds,
              mode <- [:live, :socketless],
              ta = Map.get(tokens, {a.name, kind, mode}),
              tb = Map.get(tokens, {b.name, kind, mode}),
              ta != [] and ta == tb,
              do: {{a.name, kind, mode}, {:same_token, b.name}}
      end
    end

    defp svg_rule(all) do
      svg = if Enum.any?(all, &(&1.tag == "svg")), do: [], else: [:no_svg]
      canvas = if Enum.any?(all, &(&1.tag == "canvas")), do: [:canvas], else: []
      svg ++ canvas
    end
  end
end
