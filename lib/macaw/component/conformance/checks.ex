if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance.Checks do
    @moduledoc false
    # The checks of spec/04 §2, `Conformance.checks/0`, each answering findings `{check, {where, what}}`:
    # `where` the fixture's name, and the kind and mode a render was made in, and `what`
    # the rule broken.

    alias Macaw.Component
    alias Macaw.Component.{Client, Context, Drawn, Mode}
    alias Macaw.Component.Conformance.{Held, Html, Prepared, Render, Segments, Selection}
    alias Macaw.Data.{Delivery, Schema, Table}

    @composite_roles ~w(grid tree tablist listbox radiogroup toolbar)
    @color_attrs ~w(fill stroke color stop-color flood-color lighting-color)
    @not_literal ~w(none transparent inherit currentcolor)
    @cues ~w(glyph dash pattern label position)
    @states %{
      "aria-pressed" => ~w(true false mixed),
      "aria-expanded" => ~w(true false),
      "aria-current" => ~w(page step location date time true false),
      "aria-busy" => ~w(true false)
    }
    @references ~w(aria-labelledby aria-describedby aria-controls)
    @loads ~w(src poster action formaction)
    @named_tags ~w(button select textarea)
    @named_roles ~w(button link checkbox switch tab slider menuitem option radio)
    @budget_sizes [{320, 200}, {640, 400}, {1280, 800}]
    # The contexts the :context check renders in besides the default (spec/02 §2), each
    # named by the field it changes and the value it changes it to.
    @context_probes [ratio: 2, motion: :reduce, locale: :german]

    # German, the :context check's locale that is not English's.
    @german %Macaw.Data.Format.Locale{
      decimal: ",",
      thousands: ".",
      currency: {"", " €"},
      periods: ~w(vorm. nachm.),
      days: ~w(Sonntag Montag Dienstag Mittwoch Donnerstag Freitag Samstag),
      short_days: ~w(So Mo Di Mi Do Fr Sa),
      months:
        ~w(Januar Februar März April Mai Juni Juli August September Oktober November Dezember),
      short_months: ~w(Jan Feb Mär Apr Mai Jun Jul Aug Sep Okt Nov Dez)
    }

    @doc false
    @spec run(atom(), module(), keyword()) :: [{atom(), term()}]
    def run(check, module, opts) do
      check |> what(module, opts) |> Enum.uniq() |> Enum.map(&{check, &1})
    end

    # :declarations — parameters, settings, declarations, purity, bindables, fixture events.
    defp what(:declarations, module, opts) do
      case Component.parameters(module) do
        {:error, faults} ->
          [{"parameters", {:parameters, faults}}]

        {:ok, parameters} ->
          Enum.flat_map(
            Keyword.fetch!(opts, :fixtures),
            &declarations(module, parameters, &1, opts)
          )
      end
    end

    defp what(:kinds, module, opts) do
      for {{_f, kind, _m} = where, tree} <- Render.each(module, opts, [:live]),
          all = Html.elements(tree),
          reason <- kind_rule(kind, all),
          do: {where, reason}
    end

    defp what(:modes, module, opts) do
      for {{_f, _k, mode} = where, tree} <- Render.each(module, opts, Mode.all()),
          all = Html.elements(tree),
          reason <- mode_rule(mode, tree, all),
          do: {where, reason}
    end

    defp what(:delivery, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:live, :socketless]),
          element <- Html.elements(tree),
          reason <- delivery_rule(element),
          do: {where, reason}
    end

    defp what(:headings, module, opts) do
      at2 = Render.each(module, opts, [:live], heading_level: 2)
      at3 = Map.new(Render.each(module, opts, [:live], heading_level: 3))

      for {where, tree} <- at2,
          levels = levels(tree),
          levels != [],
          reason <- heading_rule(levels, levels(Map.fetch!(at3, where))),
          do: {where, reason}
    end

    defp what(:names, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:live]),
          all = Html.elements(tree),
          element <- all,
          reason <- name_rule(element, all),
          do: {where, reason}
    end

    defp what(:keyboard, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:live]),
          element <- Html.elements(tree),
          reason <- keyboard_rule(element),
          do: {where, reason}
    end

    defp what(:colors, module, opts) do
      for {where, tree} <- Render.each(module, opts, [:live, :socketless]),
          element <- Html.elements(tree),
          reason <- color_rule(element),
          do: {where, reason}
    end

    defp what(:ids, module, opts) do
      first = Render.each(module, opts, [:live])
      again = Map.new(Render.each(module, opts, [:live]))
      other = Map.new(Render.each(module, opts, [:live], instance: "kit-b"))

      for {where, tree} <- first,
          reason <-
            id_rule(ids(tree), ids(Map.fetch!(again, where)), ids(Map.fetch!(other, where))),
          do: {where, reason}
    end

    defp what(:drawn, module, opts) do
      {:ok, info} = Component.info(module)

      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, declarations} <- [Render.setup(module, fixture)],
          state <- Drawn.all(),
          kind <- info.kinds,
          mode <- Mode.all() do
        context = Render.context(opts, fixture, mode: mode)
        assigns = Render.assigns(module, fixture, settings, declarations, context, state)
        tree = Render.render(module, kind, assigns)
        {{fixture.name, kind, mode}, tree, state}
      end
      |> Enum.reject(fn {_where, tree, _state} -> Html.readable?(tree) end)
      |> Enum.map(fn {where, _tree, state} -> {where, {:blank, state}} end)
    end

    defp what(:budget, module, opts) do
      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, declarations} <- [Render.setup(module, fixture)],
          slot <- Map.keys(declarations.slots),
          size <- @budget_sizes,
          contexts = Enum.map([1, 2], &Render.context(opts, fixture, size: size, ratio: &1)),
          what <- slot_size_findings(module, slot, settings, contexts),
          do: {{fixture.name, nil, nil}, what}
    end

    defp what(:order, module, opts) do
      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, declarations} <- [Render.setup(module, fixture)],
          slot <- Map.keys(declarations.slots),
          what <- order_findings(module, slot, settings, fixture.bindings),
          do: {{fixture.name, nil, nil}, what}
    end

    defp what(:contained, module, opts) do
      {:ok, info} = Component.info(module)

      for fixture <- Keyword.fetch!(opts, :fixtures),
          {:ok, settings, %{isolation: :contained} = declarations} <- [
            Render.setup(module, fixture)
          ],
          reason <- contained(module, info, fixture, settings, declarations, opts),
          do: {{fixture.name, nil, nil}, reason}
    end

    # :context — every fixture renders under a pixel ratio of 2 and under reduced motion,
    # the same twice, and a contained value initialized again into either context from
    # the value it replaces renders (spec/02 §2, §7.1).
    defp what(:context, module, opts) do
      rendered =
        for probe <- @context_probes,
            overrides = probed(probe),
            again = Map.new(Render.each(module, opts, [:live], overrides)),
            {where, tree} <- Render.each(module, opts, [:live], overrides),
            reason <- context_rule(tree, Map.fetch!(again, where), probe),
            do: {where, reason}

      carried =
        for fixture <- Keyword.fetch!(opts, :fixtures),
            {:ok, settings, %{isolation: :contained} = declarations} <- [
              Render.setup(module, fixture)
            ],
            probe <- @context_probes,
            reason <- carried(module, {fixture, settings, declarations}, opts, probe),
            do: {{fixture.name, nil, nil}, reason}

      rendered ++ carried
    end

    # :selection — a pure component renders under a selection, and as before under none.
    defp what(:selection, module, opts), do: Selection.findings(module, opts)

    # :prepared — prepare/2 is pure, reads only stable fields, and spares render nothing
    # it couldn't build itself.
    defp what(:prepared, module, opts), do: Prepared.findings(module, opts)

    # :held — a render given the rows its host holds answers the bytes it draws with none.
    defp what(:held, module, opts), do: Held.findings(module, opts)

    # :bindings — a fixture's bound fields renamed render the same, once names are restored.
    defp what(:bindings, module, opts) do
      {:ok, info} = Component.info(module)

      schema_findings =
        for fixture <- Keyword.fetch!(opts, :fixtures),
            {slot, _roles} <- Enum.sort(fixture.bindings),
            what <- schema_finding(fixture, slot),
            do: {{fixture.name, nil, nil}, what}

      schema_findings ++ bound_findings(module, info, opts)
    end

    # A bound slot whose delivery names the schema it was produced under is checked with
    # that schema, as a host renders it: given, and the one the delivery names.
    defp schema_finding(fixture, slot) do
      with %Delivery{schema: version} when is_binary(version) <- fixture.deliveries[slot] do
        case fixture.schemas[slot] do
          nil ->
            [{:no_schema, slot}]

          schema ->
            if Schema.version(schema) == version,
              do: [],
              else: [{:schema_mismatch, slot, Schema.version(schema), version}]
        end
      else
        _ -> []
      end
    end

    defp bound_findings(module, info, opts) do
      for fixture <- Keyword.fetch!(opts, :fixtures),
          fixture.bindings != %{},
          {:ok, settings, declarations} <- [Render.setup(module, fixture)],
          # The options refused bindings the context refuses, before anything rendered.
          %Context{} <- [Render.context(opts, fixture)],
          tokens = binding_tokens(fixture.bindings),
          {slot, roles} <- Enum.sort(fixture.bindings),
          finding <-
            bound(module, info, {fixture, settings, declarations}, slot, roles, tokens, opts),
          do: finding
    end

    # A slot's renamed fixture renders as the fixture does, in every kind; a delivery the
    # renames can't be built from is a finding of its own, its faults the delivery's.
    defp bound(module, info, {fixture, settings, declarations}, slot, roles, tokens, opts) do
      case renamed(fixture, slot, roles, tokens) do
        {:ok, renamed} ->
          for kind <- info.kinds,
              given = live(module, kind, fixture, settings, declarations, opts, %{}),
              given != live(module, kind, renamed, settings, declarations, opts, tokens),
              do: {{fixture.name, kind, :live}, {:ignores_binding, slot}}

        {:error, faults} ->
          [{{fixture.name, nil, nil}, {:unrenamable, slot, faults}}]
      end
    end

    # -- declarations ---------------------------------------------------------------------

    defp declarations(module, parameters, fixture, opts) do
      where = {fixture.name, nil, nil}

      with {:settings, {:ok, settings}} <-
             {:settings, Component.settings(module, fixture.settings)},
           {:declarations, {:ok, declarations}} <-
             {:declarations, Component.declarations(module, fixture.settings)} do
        impure =
          if Component.declarations(module, fixture.settings) == {:ok, declarations},
            do: [],
            else: [{where, :impure}]

        bindable =
          for {name, %{bindable: true} = parameter} <- parameters,
              other = other_value(parameter),
              other != :none,
              changed = Map.put(settings, name, other),
              unbuilt(module, changed) !=
                unbuilt(module, Map.put(settings, name, parameter.default)),
              do: {where, {:reads_bindable, name}}

        events =
          for event <- fixture.events,
              not Component.Declarations.emits?(declarations, event),
              do: {where, {:undeclared_event, event}}

        impure ++
          bindable ++
          events ++
          variables(module, fixture, where) ++
          wires(module, fixture, settings, declarations, opts)
      else
        {step, {:error, faults}} -> [{where, {step, faults}}]
      end
    end

    # A component's qualified parameters for the fixture's settings (spec/01 §1.1), the
    # same for equal settings.
    defp variables(module, fixture, where) do
      case Component.variables(module, fixture.settings) do
        {:ok, variables} ->
          if Component.variables(module, fixture.settings) == {:ok, variables},
            do: [],
            else: [{where, :impure_variables}]

        {:error, faults} ->
          [{where, {:variables, faults}}]
      end
    end

    # A slot's budget and reducer at a size, in a context at ratio 1 and one at ratio 2
    # (spec/01 §1.4): each one of its answers at both, and neither falling as the ratio
    # rises.
    defp slot_size_findings(module, slot, settings, [%Context{size: size} | _] = contexts) do
      budgets = Enum.map(contexts, &Component.budget(module, slot, settings, &1))
      reducers = Enum.map(contexts, &Component.reducer(module, slot, settings, &1))

      bad =
        for answer <- budgets ++ reducers,
            what <- bad_answer(answer, slot, size),
            do: what

      bad ++ falls(budgets, reducers, slot, size)
    end

    defp bad_answer({:ok, _answer}, _slot, _size), do: []

    defp bad_answer({:error, {:bad_budget, answer}}, slot, size),
      do: [{:bad_budget, slot, size, answer}]

    defp bad_answer({:error, {:bad_reducer, answer}}, slot, size),
      do: [{:bad_reducer, slot, size, answer}]

    # A budget that falls from ratio 1 to 2, `nil` (the host ceiling) the largest, and a
    # count that falls under the same reducer's name.
    defp falls(budgets, reducers, slot, size) do
      budget =
        case budgets do
          [{:ok, one}, {:ok, two}] when is_integer(one) and (is_nil(two) or two >= one) -> []
          [{:ok, nil}, {:ok, nil}] -> []
          [{:ok, one}, {:ok, two}] -> [{:budget_falls, slot, size, {one, two}}]
          _bad -> []
        end

      reducer =
        case reducers do
          [{:ok, {name, one} = at_1}, {:ok, {name, two} = at_2}] when two < one ->
            [{:reducer_falls, slot, size, {at_1, at_2}}]

          _other ->
            []
        end

      budget ++ reducer
    end

    # Every event wire a live or socketless render carries (spec/02 §8.3): a JSON object of
    # instance, name and optional value and identity, naming a declared event and the
    # context's instance.
    defp wires(module, fixture, settings, declarations, opts) do
      {:ok, info} = Component.info(module)

      for kind <- info.kinds,
          mode <- [:live, :socketless],
          context = Render.context(opts, fixture, mode: mode),
          assigns = Render.assigns(module, fixture, settings, declarations, context),
          element <- Html.elements(Render.render(module, kind, assigns)),
          what <- element_wires(element, declarations, context.instance),
          uniq: true,
          do: {{fixture.name, kind, mode}, what}
    end

    # An element's event wire, and the instance and requests a hook reads from it
    # (spec/02 §8.1, §8.5): the context's instance, and declared requests only.
    defp element_wires(element, declarations, instance) do
      event =
        case Html.attr(element, Client.event_attribute()) do
          nil -> []
          text -> wire(text, declarations, instance)
        end

      foreign =
        case Html.attr(element, Client.instance_attribute()) do
          id when id in [nil, instance] -> []
          id -> [{:foreign_instance, id}]
        end

      requests =
        case Html.attr(element, Client.requests_attribute()) do
          nil -> []
          text -> requests_rule(text, declarations)
        end

      event ++ foreign ++ requests
    end

    defp requests_rule(text, declarations) do
      case JSON.decode(text) do
        {:ok, names} when is_list(names) ->
          for name <- names, name not in declarations.requests, do: {:undeclared_request, name}

        _other ->
          [{:bad_requests_attribute, text}]
      end
    end

    defp wire(text, declarations, instance) do
      case JSON.decode(text) do
        {:ok, %{"instance" => id, "name" => name} = payload}
        when is_binary(id) and is_binary(name) and map_size(payload) <= 4 ->
          if Map.keys(payload) -- ["instance", "name", "value", "identity"] == [] do
            undeclared =
              if Component.Declarations.emits?(declarations, name),
                do: [],
                else: [{:undeclared_event, name}]

            foreign = if id == instance, do: [], else: [{:foreign_instance, id}]
            undeclared ++ foreign
          else
            [{:bad_event_payload, text}]
          end

        _other ->
          [{:bad_event_payload, text}]
      end
    end

    # The component's own answer, without declarations/2 fixing bindables at defaults.
    defp unbuilt(module, settings), do: module.declarations(settings)

    defp other_value(%{values: [_ | _] = values, default: default}),
      do: Enum.find(values, :none, &(&1 != default))

    defp other_value(%{type: :number, default: default}) when is_number(default), do: default + 1

    defp other_value(%{type: :text, default: default}) when is_binary(default),
      do: default <> "-x"

    defp other_value(%{type: :category, default: default}) when is_binary(default),
      do: default <> "-x"

    # A nil default is the parameter's value until it's given one, so any value differs.
    defp other_value(%{type: :number, default: nil}), do: 1
    defp other_value(%{type: type, default: nil}) when type in [:text, :category], do: "x"

    defp other_value(_parameter), do: :none

    # -- kinds ----------------------------------------------------------------------------

    defp kind_rule(:navigation, all) do
      navs = Enum.filter(all, &(&1.tag == "nav"))

      cond do
        navs == [] ->
          [:no_nav]

        true ->
          unnamed =
            for nav <- navs,
                not (Html.present?(Html.attr(nav, "aria-label")) or
                       Html.present?(Html.attr(nav, "aria-labelledby"))),
                do: {:unnamed_nav, Html.describe(nav)}

          hrefless =
            for nav <- navs,
                a <- Html.descendants(nav),
                a.tag == "a",
                not Map.has_key?(a.attrs, "href"),
                do: {:link_without_href, Html.describe(a)}

          unnamed ++ hrefless ++ menus(all)
      end
    end

    defp kind_rule(:control, all) do
      if Enum.any?(all, &(&1.tag in ~w(button input select textarea))),
        do: [],
        else: [:no_control]
    end

    defp kind_rule(:container, all) do
      if tabs?(all) or disclosure?(all) or dialog?(all), do: [], else: [:no_container_pattern]
    end

    defp kind_rule(:content, _all), do: []

    defp menus(all),
      do: for(e <- all, Html.attr(e, "role") == "menu", do: {:menu_role, Html.describe(e)})

    defp tabs?(all) do
      panels =
        for e <- all,
            Html.attr(e, "role") == "tabpanel",
            id = Html.attr(e, "id"),
            id != nil,
            do: id

      tabs = for e <- all, Html.attr(e, "role") == "tab", do: e

      Enum.any?(all, &(Html.attr(&1, "role") == "tablist")) and tabs != [] and
        Enum.all?(tabs, &(Html.attr(&1, "aria-controls") in panels))
    end

    defp disclosure?(all) do
      Enum.any?(all, fn e ->
        (e.tag == "details" and Enum.any?(Html.descendants(e), &(&1.tag == "summary"))) or
          (e.tag == "button" and Map.has_key?(e.attrs, "aria-expanded") and
             Html.present?(Html.attr(e, "aria-controls")))
      end)
    end

    defp dialog?(all) do
      Enum.any?(all, fn e ->
        e.tag == "dialog" or
          (Html.attr(e, "role") == "dialog" and Html.attr(e, "aria-modal") != nil and
             Html.named?(e, all))
      end)
    end

    # -- modes ----------------------------------------------------------------------------

    defp mode_rule(mode, tree, all) do
      empty = if all == [] and Html.text(tree) == "", do: [:empty], else: []

      canvas =
        if not Mode.allows?(mode, :canvas) and Enum.any?(all, &(&1.tag == "canvas")),
          do: [:canvas],
          else: []

      quiet =
        if Mode.allows?(mode, :hooks),
          do: [],
          else:
            Enum.flat_map(all, fn e ->
              Enum.reject(
                [
                  Map.has_key?(e.attrs, "phx-hook") && {:hook, Html.describe(e)},
                  e.tag == "script" && {:script, Html.describe(e)},
                  live_region?(e) && {:live_region, Html.describe(e)},
                  Map.has_key?(e.attrs, "data-mw-token") && {:token, Html.describe(e)},
                  csrf?(e) && {:csrf, Html.describe(e)},
                  wire?(e) && {:event_wire, Html.describe(e)}
                ],
                &(&1 == false)
              )
            end)

      empty ++ canvas ++ quiet
    end

    defp wire?(e),
      do:
        Map.has_key?(e.attrs, "phx-click") or
          Enum.any?(Map.keys(e.attrs), &String.starts_with?(&1, "phx-value-"))

    defp live_region?(e),
      do: Map.has_key?(e.attrs, "aria-live") or Html.attr(e, "role") in ~w(status alert log)

    defp csrf?(e),
      do:
        (e.tag == "meta" and Html.attr(e, "name") == "csrf-token") or
          (e.tag == "input" and Html.attr(e, "name") == "_csrf_token")

    # -- delivery -------------------------------------------------------------------------

    defp delivery_rule(e) do
      d = Html.describe(e)

      style = if Map.has_key?(e.attrs, "style"), do: [{:style_attribute, d}], else: []
      style_el = if e.tag == "style", do: [{:style_element, d}], else: []

      script =
        cond do
          e.tag != "script" -> []
          not Map.has_key?(e.attrs, "src") or Html.text(e) != "" -> [{:inline_script, d}]
          true -> []
        end

      handlers =
        for {name, _} <- e.attrs, String.starts_with?(name, "on"), do: {:event_attribute, d, name}

      urls =
        for {name, value} <- e.attrs,
            name in ["href", "xlink:href" | @loads],
            String.starts_with?(value |> String.trim() |> String.downcase(), "javascript:"),
            do: {:javascript_url, d, name}

      loads =
        for {name, value} <- e.attrs,
            load?(e, name),
            url <- urls_of(name, value),
            not Html.same_origin?(url),
            do: {:foreign_load, d, name}

      style ++ style_el ++ script ++ handlers ++ urls ++ loads
    end

    # A link's href is navigation, not a load; every other href, and every src, is a load.
    defp load?(e, name) when name in ["href", "xlink:href"], do: e.tag not in ["a", "area"]
    defp load?(_e, name), do: name in ["srcset" | @loads]

    defp urls_of("srcset", value),
      do:
        value
        |> String.split(",")
        |> Enum.map(&(&1 |> String.trim() |> String.split() |> List.first() || ""))

    defp urls_of(_name, value), do: [value]

    # -- headings -------------------------------------------------------------------------

    defp levels(tree) do
      for e <- Html.elements(tree), level = level(e), level != nil, do: level
    end

    defp level(%{tag: <<"h", d>>}) when d in ?1..?6, do: d - ?0

    defp level(e) do
      with "heading" <- Html.attr(e, "role"),
           {n, ""} <- Integer.parse(Html.attr(e, "aria-level") || "") do
        n
      else
        _ -> nil
      end
    end

    defp heading_rule(levels2, levels3) do
      top = if Enum.min(levels2) == 2, do: [], else: [{:top_heading, 2, Enum.min(levels2)}]

      shifted =
        if levels3 == Enum.map(levels2, &min(&1 + 1, 6)),
          do: [],
          else: [{:not_from_context, levels2, levels3}]

      top ++ shifted
    end

    # -- names ----------------------------------------------------------------------------

    defp name_rule(e, all) do
      d = Html.describe(e)

      image =
        cond do
          e.tag == "img" and not Map.has_key?(e.attrs, "alt") -> [{:unnamed, d}]
          Html.attr(e, "role") == "img" and not Html.named?(e, all) -> [{:unnamed, d}]
          true -> []
        end

      control =
        if needs_name?(e) and not Html.named?(e, all), do: [{:unnamed, d}], else: []

      states =
        for {attr, legal} <- @states,
            value = Html.attr(e, attr),
            value != nil,
            value not in legal,
            do: {:state, d, attr, value}

      ids = MapSet.new(for(x <- all, id = Html.attr(x, "id"), id != nil, do: id))

      references =
        for attr <- @references,
            value = Html.attr(e, attr),
            value != nil,
            id <- String.split(value),
            not MapSet.member?(ids, id),
            do: {:reference, d, attr, id}

      image ++ control ++ states ++ references
    end

    defp needs_name?(%{tag: "a"} = e), do: Map.has_key?(e.attrs, "href")
    defp needs_name?(%{tag: "input"} = e), do: Html.attr(e, "type") != "hidden"
    defp needs_name?(%{tag: tag}) when tag in @named_tags, do: true
    defp needs_name?(e), do: Html.attr(e, "role") in @named_roles

    # -- keyboard -------------------------------------------------------------------------

    defp keyboard_rule(e) do
      d = Html.describe(e)

      positive =
        case Integer.parse(Html.attr(e, "tabindex") || "") do
          {n, ""} when n > 0 -> [{:positive_tabindex, d}]
          _ -> []
        end

      composite =
        if Html.attr(e, "role") in @composite_roles or
             (Html.attr(e, "role") == "img" and Html.tabbable?(e)) do
          stops = Enum.count([e | Html.descendants(e)], &Html.tabbable?/1)
          if stops > 1, do: [{:tab_stops, d, stops}], else: []
        else
          []
        end

      menu = if Html.attr(e, "role") == "menu", do: [{:menu_role, d}], else: []
      positive ++ composite ++ menu
    end

    # -- colors ---------------------------------------------------------------------------

    defp color_rule(e) do
      d = Html.describe(e)
      cue = Html.attr(e, "data-mw-cue")
      bad_cue = if cue != nil and cue not in @cues, do: [{:bad_cue, d, cue}], else: []

      literals =
        for {name, value} <- e.attrs,
            name in @color_attrs,
            literal?(value),
            cue not in @cues,
            do: {:literal_color, d, name, value}

      bad_cue ++ literals
    end

    defp literal?(value) do
      v = value |> String.trim() |> String.downcase()
      not (v in @not_literal or String.starts_with?(v, "var(--mw-"))
    end

    # -- ids ------------------------------------------------------------------------------

    defp ids(tree), do: for(e <- Html.elements(tree), id = Html.attr(e, "id"), id != nil, do: id)

    defp id_rule(ids, again, other) do
      duplicates = for id <- Enum.uniq(ids -- Enum.uniq(ids)), do: {:duplicate_id, id}
      unstable = for id <- ids, id not in again, do: {:unstable, id}
      unprefixed = for id <- ids, not String.starts_with?(id, "kit-a-"), do: {:unprefixed, id}
      shared = for id <- ids, id in other, do: {:shared_across_instances, id}
      duplicates ++ unstable ++ unprefixed ++ shared
    end

    # -- drawn ----------------------------------------------------------------------------

    # -- order ----------------------------------------------------------------------------

    # An order the slot refuses, or that a fixture's bindings for the slot don't resolve.
    defp order_findings(module, slot, settings, bindings) do
      case {Component.order(module, slot, settings), bindings} do
        {{:error, {:bad_order, answer}}, _bindings} ->
          [{:bad_order, slot, answer}]

        {{:ok, _order}, %{^slot => %{} = bound}} ->
          case Component.resolve_order(module, slot, settings, bound) do
            {:ok, _fields} -> []
            {:error, {:bad_order, answer}} -> [{:unresolved_order, slot, answer}]
          end

        {{:ok, _order}, _unbound} ->
          []
      end
    end

    # -- bindings -------------------------------------------------------------------------

    # A fresh token for each field the fixture binds, numbered in field order and padded
    # to one width, so the tokens sort as their fields do past ten fields too (#73).
    defp binding_tokens(bindings) do
      fields =
        bindings
        |> Map.values()
        |> Enum.flat_map(&Map.values/1)
        |> List.flatten()
        |> Enum.uniq()
        |> Enum.sort()

      width = fields |> length() |> Kernel.-(1) |> max(0) |> Integer.to_string() |> byte_size()

      fields
      |> Enum.with_index()
      |> Map.new(fn {field, i} ->
        {field, "mwbound" <> String.pad_leading(Integer.to_string(i), width, "0")}
      end)
    end

    # The fixture with the fields bound in `slot` renamed to their tokens, in its delivery
    # and in its bindings: `{:ok, fixture}`, or the faults of the delivery it can't build.
    defp renamed(fixture, slot, roles, tokens) do
      fields = roles |> Map.values() |> List.flatten()
      renames = Map.take(tokens, fields)

      roles =
        Map.new(roles, fn
          {role, [_ | _] = fields} -> {role, Enum.map(fields, &Map.fetch!(renames, &1))}
          {role, field} -> {role, Map.fetch!(renames, field)}
        end)

      with {:ok, schemas} <- rename_schema(fixture.schemas, slot, renames),
           versions = {Map.get(fixture.schemas, slot), Map.get(schemas, slot)},
           {:ok, deliveries} <- rename_slot(fixture.deliveries, slot, renames, versions),
           do:
             {:ok,
              %{
                fixture
                | deliveries: deliveries,
                  bindings: Map.put(fixture.bindings, slot, roles),
                  schemas: schemas,
                  # The colors of a renamed field follow it (#103).
                  colors: rename_keys(Map.get(fixture, :colors, %{}), renames)
              }}
    end

    # The slot's schema with its bound fields renamed too, so units and labels read by the
    # renamed field are the ones the fixture gave (#19).
    defp rename_schema(schemas, slot, renames) do
      case Map.fetch(schemas, slot) do
        {:ok, %Schema{fields: fields}} ->
          with {:ok, renamed} <- Schema.new(rename_keys(fields, renames)),
               do: {:ok, Map.put(schemas, slot, renamed)}

        :error ->
          {:ok, schemas}
      end
    end

    # A delivery that names the given schema's version names the renamed schema's (#66), so
    # a component checking the two against each other reads the renamed pair as the given
    # one; a delivery naming another version, or none, keeps what it names.
    defp rename_slot(deliveries, slot, renames, versions) do
      case Map.fetch(deliveries, slot) do
        {:ok, delivery} ->
          with {:ok, renamed} <- rename(delivery, renames, renamed_version(delivery, versions)),
               do: {:ok, Map.put(deliveries, slot, renamed)}

        :error ->
          {:ok, deliveries}
      end
    end

    # A delivery with its fields renamed: tuple rows' names, else the rows' keys, and the
    # types' keys, as `Delivery.new/2` answers it. Rows that are a table or another struct
    # are read as row maps; rows read by position only (a tensor or tuple rows, without
    # names) have no names to rename. Rows of a hand-built delivery
    # that `Table.rows/1` refuses are its faults, under `[:rows]` as `Delivery.rows/1`
    # puts them.
    defp rename(%Delivery{} = delivery, renames, version) do
      with {:ok, rows, names} <- renamed_rows(delivery, renames) do
        Delivery.new(rows,
          served: delivery.served,
          origin: delivery.origin,
          schema: version,
          names: names,
          types: rename_keys(delivery.types, renames)
        )
      end
    end

    defp renamed_version(%Delivery{schema: version}, {%Schema{} = given, %Schema{} = renamed})
         when is_binary(version) do
      if Schema.version(given) == version, do: Schema.version(renamed), else: version
    end

    defp renamed_version(%Delivery{schema: version}, _versions), do: version

    defp renamed_rows(%Delivery{names: nil, rows: rows}, renames) do
      with {:ok, renamed} <- rename_rows(rows, renames), do: {:ok, renamed, nil}
    end

    defp renamed_rows(%Delivery{names: names, rows: rows}, renames),
      do: {:ok, rows, Enum.map(names, &rename_key(&1, renames))}

    defp rename_rows(rows, renames) do
      cond do
        Table.unnamed?(rows) -> {:ok, rows}
        is_struct(rows) -> read_and_rename(rows, renames)
        is_list(rows) -> {:ok, Enum.map(rows, &rename_row(&1, renames))}
        true -> {:ok, rename_keys(rows, renames)}
      end
    end

    defp read_and_rename(rows, renames) do
      case Table.rows(rows) do
        {:ok, read} ->
          rename_rows(read, renames)

        {:error, faults} ->
          {:error, Enum.map(faults, fn {path, why} -> {[:rows | path], why} end)}
      end
    end

    defp rename_row(%_{} = row, _renames), do: row
    defp rename_row(%{} = row, renames), do: rename_keys(row, renames)

    defp rename_row({name, column}, renames) when is_list(column),
      do: {rename_key(name, renames), column}

    defp rename_row(row, _renames), do: row

    defp rename_keys(map, renames),
      do: Map.new(map, fn {key, value} -> {rename_key(key, renames), value} end)

    defp rename_key(key, renames) when is_atom(key) or is_binary(key),
      do: Map.get(renames, to_string(key), key)

    defp rename_key(key, _renames), do: key

    # A live render's markup, its tokens mapped back to their fields, read as a tree. A
    # drawn token follows the rows, so renaming changes it: its value is not compared.
    # Each element's children are compared as a multiset, never by their order, so a
    # component that orders what it draws by field name reads the same renamed (#73).
    defp live(module, kind, fixture, settings, declarations, opts, tokens) do
      context = Render.context(opts, fixture)
      assigns = Render.assigns(module, fixture, settings, declarations, context)
      back = Map.new(tokens, fn {field, token} -> {token, field} end)

      module
      |> Render.markup(kind, assigns)
      |> IO.iodata_to_binary()
      |> restore(back)
      |> Html.parse()
      |> untokened()
      |> unordered()
    end

    defp unordered(nodes) when is_list(nodes), do: nodes |> Enum.map(&unordered/1) |> Enum.sort()

    defp unordered({tag, attrs, children}) when is_binary(tag),
      do: {tag, attrs, unordered(children)}

    defp unordered(node), do: node

    defp restore(markup, back) when map_size(back) == 0, do: markup
    defp restore(markup, back), do: String.replace(markup, Map.keys(back), &Map.fetch!(back, &1))

    defp untokened(nodes) when is_list(nodes), do: Enum.map(nodes, &untokened/1)

    defp untokened({tag, attrs, children}) when is_binary(tag) do
      attrs =
        for {name, value} <- attrs, do: {name, if(name == "data-mw-token", do: "", else: value)}

      {tag, attrs, untokened(children)}
    end

    defp untokened(node), do: node

    # -- context --------------------------------------------------------------------------

    # The context fields a probe sets: the locale is one of the preferences, the others
    # each a field of their own.
    defp probed({:locale, :german}),
      do: [preferences: Map.put(struct(Context).preferences, :locale, @german)]

    defp probed(probe), do: [probe]

    # A render under another ratio, motion or locale reads, and is the same for the same
    # assigns.
    defp context_rule(tree, again, probe) do
      blank = if Html.readable?(tree), do: [], else: [{:blank_under, probe}]
      blank ++ if(tree == again, do: [], else: [{:unstable_under, probe}])
    end

    # A host whose context's ratio, motion or locale changes initializes the value again
    # from the one it replaces (spec/02 §7.1): it renders, equal for equal inputs.
    defp carried(module, {fixture, settings, declarations}, opts, probe) do
      {:ok, info} = Component.info(module)
      from = Render.value(module, fixture, settings, Render.context(opts, fixture))
      context = Render.context(opts, fixture, probed(probe))
      again = Component.init(module, settings, context, from)
      draw(module, info, context, settings, declarations, again)

      if Component.init(module, settings, context, from) == again,
        do: [],
        else: [{:impure_carry, probe}]
    end

    # -- contained ------------------------------------------------------------------------

    defp contained(module, info, fixture, settings, declarations, opts) do
      {:ok, parameters} = Component.parameters(module)
      context = Render.context(opts, fixture)

      # Qualified parameters bound too (spec/01 §1.1); faults are :declarations' finding.
      variables =
        case Component.variables(module, fixture.settings) do
          {:ok, variables} -> variables
          {:error, _faults} -> %{}
        end

      run = fn ->
        value = Render.value(module, fixture, settings, context)

        for {name, %{bindable: true, default: default}} <-
              Enum.sort(parameters) ++ Enum.sort(variables),
            reduce: value,
            do: (v -> Component.bound(module, v, name, default))
      end

      value = run.()
      draw = fn v -> draw(module, info, context, settings, declarations, v) end
      draw.(value)

      impure = if run.() == value, do: [], else: [:impure_value]

      impure ++
        unpaired_tick(module) ++
        reinit(module, settings, context, value, draw) ++
        tick(module, Render.value(module, fixture, settings, context, 0), draw) ++
        Enum.flat_map(declarations.requests, &request(module, value, &1, fixture, draw)) ++
        Segments.findings(
          module,
          info.kinds,
          Render.context(opts, fixture, mode: :socketless),
          settings,
          declarations,
          value
        )
    end

    defp draw(module, info, context, settings, declarations, value) do
      for kind <- info.kinds do
        {:ok, assigns} =
          Macaw.Component.Assigns.new(
            context: context,
            settings: settings,
            declarations: declarations,
            drawn: :live,
            deliveries: %{},
            value: value,
            prepared: Render.prepared(module, settings, context)
          )

        Render.render(module, kind, assigns)
      end
    end

    # The tick callbacks come as a pair (spec/02 §7.2): one without the other is never
    # ticked, which is the component's bug.
    # clock/2 needs the pair too (§7.4): nothing would move its ease on.
    defp unpaired_tick(module) do
      missing =
        for {name, arity} <- [tick_interval: 1, tick: 2],
            not Component.exported?(module, name, arity),
            do: "#{name}/#{arity}"

      unpaired = if length(missing) == 1, do: [{:unpaired_tick, hd(missing)}], else: []

      unticked =
        if missing != [] and Component.exported?(module, :clock, 2),
          do: [{:unticked_clock, missing}],
          else: []

      unpaired ++ unticked
    end

    # A value initialized again from the one it replaces renders, and equal inputs give
    # equal values (spec/02 §7.1).
    defp reinit(module, settings, context, value, draw) do
      if Component.exported?(module, :init, 3) do
        again = Component.init(module, settings, context, value)
        draw.(again)
        if Component.init(module, settings, context, value) == again, do: [], else: [:impure_init]
      else
        []
      end
    end

    # A value built with the clock renders; its interval is a positive integer or nil, and
    # a tick at that interval answers a value that renders, equal for equal inputs
    # (spec/02 §7.2, §7.4).
    defp tick(module, value, draw) do
      draw.(value)

      case Component.tick_interval(module, value) do
        {:ok, nil} ->
          []

        {:ok, ms} ->
          ticked = Component.tick(module, value, ms)
          draw.(ticked)
          if Component.tick(module, value, ms) == ticked, do: [], else: [:impure_tick]

        {:error, {:bad_tick_interval, answer}} ->
          [{:bad_tick_interval, answer}]
      end
    end

    # Every declared request is answered with a value that renders, equal for equal inputs
    # (spec/02 §7.3); the payload is the fixture's for the name, else nil.
    defp request(module, value, name, fixture, draw) do
      asked = {name, Map.get(fixture.requests, name)}

      case Component.request(module, value, asked) do
        {:ok, {_answer, answered} = answer} ->
          draw.(answered)

          if Component.request(module, value, asked) == {:ok, answer},
            do: [],
            else: [{:impure_request, name}]

        {:error, :no_request} ->
          [{:unanswered_request, name}]

        {:error, {:bad_request, answer}} ->
          [{:bad_request, name, answer}]
      end
    end
  end
end
