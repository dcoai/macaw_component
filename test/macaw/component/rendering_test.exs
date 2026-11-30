defmodule Macaw.Component.RenderingTest do
  # The assigns, the context, the modes, drawn states, the contained value and the client
  # names (spec/02 §1–3, §6–8).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Client, Context, Declarations, Drawn, Mode}
  alias Macaw.Component.Test.{Broken, Cards, Scene, Work}
  alias Macaw.Component.Test.Honest.Stat
  alias Macaw.Data.Delivery
  alias Macaw.Data.Format.Locale

  doctest Context
  doctest Mode
  doctest Drawn
  doctest Client

  @now ~U[2026-10-28 12:00:00Z]

  defp context(attrs \\ []),
    do:
      elem(
        Context.new(
          Keyword.merge([mode: :live, instance: "c1", size: {640, 400}, now: @now], attrs)
        ),
        1
      )

  @tag verifies: "held-assign"
  test "held-assign: held is nil when left out, kept as given when a map, and anything else a fault" do
    {:ok, pure} = Declarations.new([], nil)

    base = [
      context: context(),
      settings: %{},
      declarations: pure,
      drawn: :live,
      deliveries: %{},
      value: nil
    ]

    {:ok, assigns} = Assigns.new(base)
    assert assigns.held == nil
    assert Assigns.new(Keyword.put(base, :held, nil)) == {:ok, assigns}

    held = %{{{"c1"}, {"v", 0}} => ["<li>", "a", "</li>"]}
    assert {:ok, %{held: ^held}} = Assigns.new(Keyword.put(base, :held, held))
    assert {:ok, %{held: %{}}} = Assigns.new(Keyword.put(base, :held, %{}))

    for bad <- [[:rows], {:held, 1}, "rows"],
        do:
          assert(Assigns.new(Keyword.put(base, :held, bad)) == {:error, [{[:held], :bad_value}]})
  end

  @tag verifies: "assigns-keys"
  test "assigns are the eight keys; a missing or unknown key is a fault; prepared and held default to nil; a pure value is nil" do
    assert Assigns.keys() ==
             [:context, :settings, :declarations, :drawn, :deliveries, :value, :prepared, :held]

    {:ok, pure} = Declarations.new([], nil)
    {:ok, contained} = Declarations.new([isolation: :contained], nil)

    base = [
      context: context(),
      settings: %{},
      declarations: pure,
      drawn: :live,
      deliveries: %{},
      value: nil
    ]

    assert {:ok, assigns} = Assigns.new(base)
    assert Map.keys(assigns) |> Enum.sort() == Enum.sort(Assigns.keys())
    assert assigns.prepared == nil
    assert Assigns.new(Keyword.put(base, :prepared, nil)) == {:ok, assigns}

    assert {:ok, %{prepared: {:format, 2}}} =
             Assigns.new(Keyword.put(base, :prepared, {:format, 2}))

    assert {:ok, %{prepared: nil}} = Assigns.new(Map.new(base))

    assert assigns.held == nil

    assert {:ok, _} =
             Assigns.new(Keyword.merge(base, declarations: contained, value: %{state: 1}))

    assert {:error, faults} =
             Assigns.new(
               Keyword.merge(Keyword.delete(base, :deliveries),
                 viewer: "u1",
                 drawn: :busy,
                 value: 1
               )
             )

    assert faults == [
             {[:deliveries], :required},
             {[:drawn], :bad_value},
             {[:value], :pure_has_no_value},
             {[:viewer], :unknown_key}
           ]
  end

  @tag verifies: "prepare-dispatch"
  test "prepare-dispatch: prepare/3 answers nil without prepare/2, the data with it, its faults, and a bad_prepare fault otherwise" do
    ctx = context()
    assert {:prepare, 3} in Component.__info__(:functions)
    assert Component.prepare(Cards, %{}, ctx) == {:ok, nil}

    {:ok, settings} = Component.settings(Stat, %{"places" => 1})

    assert Component.prepare(Stat, settings, ctx) ==
             {:ok, %{places: 1, decimal: ".", thousands: ","}}

    prepare = fn flaw ->
      {:ok, settings} = Component.settings(Broken.Prepared, %{"flaw" => flaw})
      Component.prepare(Broken.Prepared, settings, ctx)
    end

    assert prepare.("none") == {:ok, "."}
    assert prepare.("faults") == {:error, [{["flaw"], :unpreparable}]}
    assert prepare.("malformed") == {:error, [{[], {:bad_prepare, :prepared}}]}

    assert prepare.("bad_faults") ==
             {:error, [{[], {:bad_prepare, {:error, [:unpreparable]}}}]}

    assert Component.format_fault({[], {:bad_prepare, :prepared}}) ==
             "prepare/2 answered :prepared"
  end

  @tag verifies: "prepared-render"
  test "prepared-render: a component without prepare/2 renders unchanged; one with it receives what it prepared" do
    ctx = context()
    {:ok, declarations} = Component.declarations(Cards, %{})
    {:ok, settings} = Component.settings(Cards, %{})

    six = [
      context: ctx,
      settings: settings,
      declarations: declarations,
      drawn: :live,
      deliveries: %{},
      value: nil
    ]

    {:ok, unprepared} = Assigns.new(six)
    assert Map.fetch(unprepared, :prepared) == {:ok, nil}
    assert Component.prepare(Cards, settings, ctx) == {:ok, nil}
    {:ok, prepared} = Assigns.new(Keyword.put(six, :prepared, nil))
    assert unprepared == prepared
    assert html(Cards.render(:content, unprepared)) == html(Cards.render(:content, prepared))

    # Stat renders the format it is handed, so what it prepared is what it draws with.
    {:ok, settings} = Component.settings(Stat, %{"places" => 1})
    {:ok, declarations} = Component.declarations(Stat, %{"places" => 1})
    {:ok, format} = Component.prepare(Stat, settings, ctx)
    base = Keyword.merge(six, settings: settings, declarations: declarations)

    render = fn data ->
      html(Stat.render(:content, elem(Assigns.new(base ++ [prepared: data]), 1)))
    end

    assert render.(format) == "<p>Total: <data>1,234.5</data></p>"
    assert render.(nil) == render.(format)
    assert render.(%{format | decimal: "~"}) == "<p>Total: <data>1,234~5</data></p>"

    {:ok, locale} = Locale.new(decimal: ",", thousands: ".", currency: {"", " €"})
    german = context(preferences: %{zone: "UTC", units: :us, shortcuts: %{}, locale: locale})
    assert {:ok, %{decimal: ",", thousands: "."}} = Component.prepare(Stat, settings, german)

    assert Context.stable_fields() ==
             [
               :instance,
               :root_font_size,
               :heading_level,
               :theme,
               :preferences,
               :bindings,
               :schemas,
               :colors
             ]

    assert Context.stable_fields() -- Context.fields() == []
  end

  defp html(safe), do: safe |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

  @tag verifies: "context-new"
  test "a context defaults its font size, level, theme and preferences; every bad field at once" do
    ctx = context()
    assert %{root_font_size: 16, heading_level: 2, measured: false} = ctx
    assert ctx.theme == Macaw.Layers.Theme.default()

    assert ctx.preferences ==
             %{zone: "Etc/UTC", units: :as_posted, shortcuts: %{}, locale: Locale.english()}

    assert Context.fields() ==
             [
               :mode,
               :instance,
               :size,
               :measured,
               :ratio,
               :root_font_size,
               :heading_level,
               :theme,
               :preferences,
               :motion,
               :now,
               :bindings,
               :schemas,
               :link,
               :selection,
               :colors
             ]

    assert {:error, faults} =
             Context.new(
               mode: :paper,
               instance: "a b",
               size: {0, 10},
               measured: 1,
               root_font_size: -1,
               heading_level: 7,
               theme: :dark,
               preferences: %{zone: "", units: :as_posted, shortcuts: %{}},
               now: "now",
               viewer: "u"
             )

    assert faults == [
             {[:heading_level], :not_a_level},
             {[:instance], :bad_id},
             {[:measured], :not_a_boolean},
             {[:mode], {:unknown_mode, :paper}},
             {[:now], :not_a_datetime},
             {[:preferences], {:zone, ""}},
             {[:root_font_size], :not_positive},
             {[:size], :not_a_size},
             {[:theme], :not_a_theme},
             {[:viewer], :unknown_key}
           ]

    assert {:error, [{[:instance], :required}, {[:now], :required}]} =
             Context.new(mode: :live, size: {1, 1})

    assert {:error, [{[:preferences], {:units, :imperial_ish}}]} =
             Context.new(
               mode: :live,
               instance: "a",
               size: {1, 1},
               now: @now,
               preferences: %{zone: "UTC", units: :imperial_ish, shortcuts: %{}}
             )
  end

  @tag verifies: "context-locale"
  test "context-locale: preferences carry English by default, keep a locale given, and refuse one that is no Locale" do
    # The locale is the viewer's: preferences without one carry English's, one given is
    # kept, and a value that is no Locale is a fault at its key.
    attrs = [mode: :live, instance: "a", size: {1, 1}, now: @now]
    {:ok, german} = Locale.new(decimal: ",", thousands: ".", currency: {"", " €"})

    assert {:ok, %{preferences: %{units: :us, locale: english}}} =
             Context.new(attrs ++ [preferences: %{zone: "UTC", units: :us, shortcuts: %{}}])

    assert english == Locale.english()

    assert {:ok, %{preferences: %{locale: ^german}}} =
             Context.new(
               attrs ++
                 [preferences: %{zone: "UTC", units: :us, shortcuts: %{}, locale: german}]
             )

    assert {:error, [{[:preferences], {:zone, ""}}, {[:preferences, :locale], :not_a_locale}]} =
             Context.new(
               attrs ++ [preferences: %{zone: "", units: :us, shortcuts: %{}, locale: "de"}]
             )

    assert {:error, [{[:preferences], :not_preferences}]} =
             Context.new(
               attrs ++ [preferences: %{zone: "UTC", units: :us, shortcuts: %{}, lang: german}]
             )
  end

  # The calls to Theme.default/0 `fun` makes in a process of its own, traced in a session
  # of this test's alone, so no other test's tracing reaches it or is reached.
  defp default_theme_calls(fun) do
    session = :trace.session_create(:context_new_cost, self(), [])
    1 = :trace.function(session, {Macaw.Layers.Theme, :default, 0}, true, [:local])
    tag = make_ref()
    {pid, monitor} = spawn_monitor(fn -> receive do: (^tag -> fun.()) end)
    1 = :trace.process(session, pid, true, [:call])
    send(pid, tag)
    receive do: ({:DOWN, ^monitor, :process, ^pid, :normal} -> :ok)
    delivered = :erlang.trace_delivered(pid)
    receive do: ({:trace_delivered, ^pid, ^delivered} -> :ok)
    true = :trace.session_destroy(session)
    calls(pid, 0)
  end

  defp calls(pid, n) do
    receive do
      {:trace, ^pid, :call, {Macaw.Layers.Theme, :default, []}} -> calls(pid, n + 1)
    after
      0 -> n
    end
  end

  @required [mode: :live, instance: "c1", size: {640, 400}, now: @now]

  @tag verifies: "context-new-cost"
  test "context-new-cost: a given theme is never the default's work, and the cost is bounded" do
    theme = Macaw.Layers.Theme.default()
    themed = @required ++ [theme: theme]

    assert default_theme_calls(fn -> {:ok, _} = Context.new(themed) end) == 0
    assert default_theme_calls(fn -> {:ok, _} = Context.new(Map.new(themed)) end) == 0
    # The trace sees the call where there is one, so the zero above is not the trace's.
    assert default_theme_calls(fn -> {:ok, _} = Context.new(@required) end) == 1

    every =
      @required ++
        [
          measured: true,
          ratio: 2,
          root_font_size: 16,
          heading_level: 3,
          theme: theme,
          preferences: %{zone: "Etc/UTC", units: :as_posted, shortcuts: %{}},
          motion: :reduce,
          bindings: %{"rows" => %{"x" => "t", "y" => ["a", "b"]}},
          schemas: %{},
          link: nil
        ]

    # Counted 2026-11-18 (#79): given a theme 85 reductions, was 205 (a map of the
    # attributes, a take, a struct and a pass over every field); every field given 278,
    # was 426. The bounds leave a sixth for the runtime's drift, under the old counts.
    assert {count, {:ok, %Context{theme: ^theme}}} = Work.gate(fn -> Context.new(themed) end)
    assert count <= 100, "Context.new/1 given a theme: #{count} reductions"
    assert {count, {:ok, %Context{}}} = Work.gate(fn -> Context.new(every) end)
    assert count <= 325, "Context.new/1 given every field: #{count} reductions"
  end

  # For each field, a value it keeps and a value it faults on, with the fault.
  @judged [
    mode: {:live, :paper, [{[:mode], {:unknown_mode, :paper}}]},
    instance: {"c1", "a b", [{[:instance], :bad_id}]},
    size: {{1, 1}, {0, 1}, [{[:size], :not_a_size}]},
    measured: {true, 1, [{[:measured], :not_a_boolean}]},
    ratio: {2, 0, [{[:ratio], :not_positive}]},
    root_font_size: {16, -1, [{[:root_font_size], :not_positive}]},
    heading_level: {3, 7, [{[:heading_level], :not_a_level}]},
    theme: {:theme, :dark, [{[:theme], :not_a_theme}]},
    preferences:
      {%{zone: "UTC", units: :as_posted, shortcuts: %{}},
       %{zone: "", units: :as_posted, shortcuts: %{}}, [{[:preferences], {:zone, ""}}]},
    motion: {:reduce, :slow, [{[:motion], {:unknown_motion, :slow}}]},
    now: {@now, "now", [{[:now], :not_a_datetime}]},
    bindings:
      {%{"s" => %{"x" => "t"}}, %{"" => 1},
       [{[:bindings, ""], :bad_name}, {[:bindings, ""], :not_a_map}]},
    schemas: {%{}, :x, [{[:schemas], :not_a_map}]},
    link: {nil, :link, [{[:link], :not_a_function}]},
    selection:
      {[%{fields: ["id"], value: 1}], [%{fields: [], value: 1}],
       [{[:selection], :not_a_selection}]}
  ]

  @tag verifies: "context-new-cost"
  property "context-new-cost: in any order, as a list or a map, a context answers the faults of the values it keeps" do
    theme = Macaw.Layers.Theme.default()
    value = fn v -> if v == :theme, do: theme, else: v end

    # Each field absent, kept or faulting, after an earlier value of either sort that a
    # keyword list gives and its last replaces; and an unknown key or none.
    field =
      fixed_list([
        member_of([:absent, :good, :bad]),
        member_of([nil, :good, :bad]),
        boolean()
      ])

    check all(
            picks <- fixed_list(Enum.map(@judged, fn _ -> field end)),
            unknown? <- boolean(),
            seed <- integer()
          ) do
      chosen =
        for {{key, {good, bad, faults}}, [last, earlier, _]} <- Enum.zip(@judged, picks),
            last != :absent,
            do: {key, {value.(good), value.(bad), faults}, last, earlier}

      kept =
        for {key, {good, bad, _}, last, _} <- chosen,
            do: {key, if(last == :good, do: good, else: bad)}

      earlier =
        for {key, {good, bad, _}, _, e} <- chosen,
            e != nil,
            do: {key, if(e == :good, do: good, else: bad)}

      unknown = if unknown?, do: [viewer: "u"], else: []

      expected =
        Enum.sort_by(
          for(
            key <- Keyword.keys(@required),
            not Keyword.has_key?(kept, key),
            do: {[key], :required}
          ) ++
            for({_key, {_, _, faults}, :bad, _} <- chosen, fault <- faults, do: fault) ++
            for({key, _} <- unknown, do: {[key], :unknown_key}),
          &elem(&1, 0)
        )

      :rand.seed(:exsss, {seed, 1, 2})
      list = Enum.shuffle(earlier ++ unknown) ++ Enum.shuffle(kept)

      for attrs <- [list, Map.new(list)] do
        case expected do
          [] ->
            assert {:ok, context} = Context.new(attrs)
            for {key, v} <- kept, do: assert(Map.fetch!(context, key) == locale(key, v))
            if not Keyword.has_key?(kept, :theme), do: assert(context.theme == theme)

          faults ->
            assert Context.new(attrs) == {:error, faults}
        end
      end
    end
  end

  # Bindings and schemas as a host's validation leaves them: any slots, roles and fields.
  defp valid_bindings,
    do:
      map_of(
        id_name(),
        map_of(id_name(), one_of([id_name(), list_of(id_name(), min_length: 1)])),
        max_length: 4
      )

  defp valid_schemas(schema), do: map_of(id_name(), constant(schema), max_length: 4)

  @tag verifies: "context-validated"
  property "context-validated: for valid parts, in any order, as a list or a map, validated/1 is the context new/1 answers" do
    assert Code.ensure_loaded?(Context) and function_exported?(Context, :validated, 1),
           "Context.validated/1 builds a context from validated parts"

    theme = Macaw.Layers.Theme.default()
    schema = Macaw.Data.Schema.new!(%{"t" => %{type: :time, label: "Time"}})
    value = fn v -> if v == :theme, do: theme, else: v end
    optional = Keyword.drop(@judged, Keyword.keys(@required) ++ [:bindings, :schemas])

    check all(
            picks <- fixed_list(Enum.map(optional, fn _ -> boolean() end)),
            bindings <- one_of([constant(:absent), valid_bindings()]),
            schemas <- one_of([constant(:absent), valid_schemas(schema)]),
            repeated <- member_of(Keyword.keys(@required)),
            seed <- integer()
          ) do
      given =
        for {{key, {good, _bad, _faults}}, true} <- Enum.zip(optional, picks),
            do: {key, value.(good)}

      parts =
        for {key, v} <- [bindings: bindings, schemas: schemas], v != :absent, do: {key, v}

      :rand.seed(:exsss, {seed, 1, 2})
      # A repeated key is a valid keyword list too: both constructors keep its last value.
      list =
        [{repeated, Keyword.fetch!(@required, repeated)}] ++
          Enum.shuffle(@required ++ given ++ parts)

      for attrs <- [list, Map.new(list)] do
        assert {:ok, Context.validated(attrs)} == Context.new(attrs)
      end
    end
  end

  @tag verifies: "context-validated-cost"
  test "context-validated-cost: building from validated parts costs less than judging them, and is bounded" do
    assert Code.ensure_loaded?(Context) and function_exported?(Context, :validated, 1),
           "Context.validated/1 builds a context from validated parts"

    theme = Macaw.Layers.Theme.default()

    schema =
      Macaw.Data.Schema.new!(%{
        "t" => %{type: :time},
        "in" => %{type: :number, unit: "By"},
        "out" => %{type: :number, unit: "By"}
      })

    # A cell as macaw renders one: its env, and the bindings and schemas of three slots.
    cell =
      @required ++
        [
          heading_level: 3,
          theme: theme,
          preferences: %{zone: "Etc/UTC", units: :as_posted, shortcuts: %{}},
          bindings: %{
            "points" => %{"x" => "t", "y" => ["in", "out"]},
            "events" => %{"time" => "t", "label" => "in"},
            "totals" => %{"value" => "out"}
          },
          schemas: %{"points" => schema, "events" => schema, "totals" => schema},
          link: nil
        ]

    # Counted 2026-11-18 (#86): new/1 353 reductions, validated/1 52; as a map 380 and
    # 89. The bounds leave a sixth for the runtime's drift; validated/1 must stay under a
    # third of new/1's, whose judgment of the bindings and schemas it skips.
    assert {judged, {:ok, context}} = Work.gate(fn -> Context.new(cell) end)
    assert {trusted, ^context} = Work.gate(fn -> Context.validated(cell) end)
    assert trusted <= 62, "Context.validated/1: #{trusted} reductions"
    assert trusted * 3 <= judged, "validated/1 #{trusted} reductions, new/1 #{judged}"

    map = Map.new(cell)
    assert {judged, {:ok, context}} = Work.gate(fn -> Context.new(map) end)
    assert {trusted, ^context} = Work.gate(fn -> Context.validated(map) end)
    assert trusted <= 105, "Context.validated/1 given a map: #{trusted} reductions"
    assert trusted * 3 <= judged, "given a map, validated/1 #{trusted}, new/1 #{judged}"
  end

  defp locale(:preferences, p), do: Map.put(p, :locale, Locale.english())
  defp locale(_key, v), do: v

  # A field name, and a value an identity field holds: any term but nil, a list or a map
  # that is no struct.
  defp id_name, do: string(:alphanumeric, min_length: 1)

  defp id_value,
    do:
      one_of([
        string(:printable),
        integer(),
        float(),
        boolean(),
        filter(atom(:alphanumeric), &(&1 != nil)),
        constant(@now),
        tuple({float(), float()})
      ])

  defp id_entry, do: fixed_map(%{fields: list_of(id_name(), min_length: 1), value: id_value()})

  # An entry the context refuses, each in one way.
  defp bad_id_entry do
    one_of([
      map(id_value(), &%{fields: [], value: &1}),
      map(id_value(), &%{fields: [""], value: &1}),
      map(id_value(), &%{fields: [:id], value: &1}),
      map(id_value(), &%{fields: "id", value: &1}),
      map(id_value(), &%{fields: ["id" | "key"], value: &1}),
      constant(%{fields: ["id"]}),
      map(id_value(), &%{fields: ["id"], value: &1, extra: true}),
      constant(%{fields: ["id"], value: nil}),
      map(id_value(), &%{fields: ["id"], value: [&1]}),
      map(id_value(), &%{fields: ["id"], value: %{"id" => &1}}),
      id_value()
    ])
  end

  @tag verifies: "context-selection"
  property "context-selection: nil by default, a selection kept, anything else not_a_selection" do
    # A context built without it is the value it was: the field is nil, and nil given is
    # the same context.
    assert %{selection: nil} = context()
    assert context(selection: nil) == context()
    assert %{selection: nil} = struct(Context)

    attrs = [mode: :live, instance: "a", size: {1, 1}, now: @now]

    check all(entries <- list_of(id_entry(), min_length: 1)) do
      assert {:ok, %{selection: ^entries}} = Context.new(attrs ++ [selection: entries])

      assert {:ok, %{selection: ^entries}} =
               Context.new(Map.new(attrs ++ [selection: entries]))
    end

    bad =
      one_of([
        constant([]),
        id_value(),
        constant(%{}),
        map(id_entry(), &[&1 | :tail]),
        bind(list_of(id_entry()), fn good ->
          bind(bad_id_entry(), fn wrong ->
            map(integer(0..length(good)), &List.insert_at(good, &1, wrong))
          end)
        end)
      ])

    check all(selection <- bad) do
      assert Context.new(attrs ++ [selection: selection]) ==
               {:error, [{[:selection], :not_a_selection}]}
    end
  end

  # A row holding `value` at one of `fields`, by either spelling of the field's name, and
  # every other of them holding something else.
  defp holding(fields, value, at, atom?) do
    for {field, i} <- Enum.with_index(fields), into: %{} do
      key = if atom? and i == at, do: String.to_atom(field), else: field
      {key, if(i == at, do: value, else: {:other, value})}
    end
  end

  @tag verifies: "context-selected"
  property "context-selected: a row matches an entry by any of its fields; a composite identity needs every entry" do
    attrs = [mode: :live, instance: "a", size: {1, 1}, now: @now]

    # Entries over disjoint fields, each held at one of them, by either spelling.
    check all(
            entries <- list_of(id_entry(), min_length: 1, max_length: 4),
            picks <- list_of({integer(0..10), boolean()}, length: length(entries)),
            missing <- integer(0..(length(entries) - 1))
          ) do
      entries =
        for {%{fields: fields} = entry, i} <- Enum.with_index(entries),
            do: %{entry | fields: Enum.uniq(Enum.map(fields, &"e#{i}-#{&1}"))}

      assert {:ok, ctx} = Context.new(attrs ++ [selection: entries])

      rows =
        for {%{fields: fields, value: value}, {at, atom?}} <- Enum.zip(entries, picks),
            do: holding(fields, value, rem(at, length(fields)), atom?)

      row = Enum.reduce(rows, %{}, &Map.merge/2)
      assert Context.selected?(ctx, row)

      # One entry held at none of its fields: the row no longer holds the selection.
      %{fields: fields, value: value} = Enum.at(entries, missing)
      unheld = Map.drop(row, fields ++ Enum.map(fields, &String.to_atom/1))
      unheld = Map.merge(unheld, Map.new(fields, &{&1, {:other, value}}))
      refute Context.selected?(ctx, unheld)

      # With no selection no row holds it.
      refute Context.selected?(context(), row)
    end
  end

  @tag verifies: "context-ratio-motion"
  test "context-ratio-motion: ratio 1 and motion full by default; a bad ratio or motion is a fault at its key" do
    assert %{ratio: 1, motion: :full} = context()
    assert Context.motions() == [:full, :reduce]

    attrs = [mode: :live, instance: "a", size: {1, 1}, now: @now]

    assert {:ok, %{ratio: 2.5, motion: :reduce}} =
             Context.new(attrs ++ [ratio: 2.5, motion: :reduce])

    for ratio <- [0, -1, "2", nil] do
      assert Context.new(attrs ++ [ratio: ratio]) == {:error, [{[:ratio], :not_positive}]}
    end

    for motion <- [:reduced, "reduce", nil] do
      assert Context.new(attrs ++ [motion: motion]) ==
               {:error, [{[:motion], {:unknown_motion, motion}}]}
    end

    assert {:error, [{[:motion], _}, {[:ratio], :not_positive}]} =
             Context.new(attrs ++ [ratio: 0, motion: :none])
  end

  @tag verifies: "context-bindings"
  test "a context carries the resolved bindings, %{} by default; a bad one is a fault at its path" do
    assert context().bindings == %{}

    bindings = %{"points" => %{"x" => "t", "y" => ["in", "out"]}, "labels" => %{}}
    assert context(bindings: bindings).bindings == bindings

    assert {:error, faults} =
             Context.new(
               mode: :live,
               instance: "c1",
               size: {1, 1},
               now: @now,
               bindings: %{
                 "" => %{"x" => "t"},
                 "a" => %{"x" => "", "y" => [], "z" => ["t", :u], :w => "t"},
                 "b" => [x: "t"]
               }
             )

    assert Enum.sort(faults) == [
             {[:bindings, ""], :bad_name},
             {[:bindings, "a", :w], :bad_name},
             {[:bindings, "a", "x"], :not_a_field},
             {[:bindings, "a", "y"], :not_a_field},
             {[:bindings, "a", "z"], :not_a_field},
             {[:bindings, "b"], :not_a_map}
           ]

    for bad <- [[], "points", %{"points" => nil}] do
      assert {:error, [{[:bindings | _], _reason}]} =
               Context.new(mode: :live, instance: "c1", size: {1, 1}, now: @now, bindings: bad)
    end
  end

  @tag verifies: "context-colors"
  test "a context carries the page's colors; color/3 looks a value up, every bad one a fault" do
    import Macaw.Layers.Color, only: [sigil_RGB: 2]

    assert context().colors == %{}

    colors = %{"platform" => %{"ios" => ~RGB"#3b6fa8", 7 => {:color, "good"}}}
    ctx = context(colors: colors)

    assert ctx.colors == colors
    assert Context.color(ctx, "platform", "ios") == {:ok, ~RGB"#3b6fa8"}
    assert Context.color(ctx, :platform, :ios) == {:ok, ~RGB"#3b6fa8"}
    assert Context.color(ctx, "platform", 7) == {:ok, {:color, "good"}}
    assert Context.color(ctx, "platform", "web") == :error
    assert Context.color(ctx, "team", "a") == :error

    base = [mode: :live, instance: "c1", size: {640, 400}, now: @now]

    assert {:error, faults} =
             Context.new(
               base ++
                 [colors: %{"" => %{}, "a" => :red, "b" => %{"x" => "#ff0000", "y" => 3}}]
             )

    assert Enum.sort(faults) ==
             Enum.sort([
               {[:colors, ""], :bad_name},
               {[:colors, "a"], :not_a_map},
               {[:colors, "b", "x"], :not_a_color},
               {[:colors, "b", "y"], :not_a_color}
             ])

    assert Context.new(base ++ [colors: [:red]]) == {:error, [{[:colors], :not_a_map}]}
    assert Context.validated(base ++ [colors: colors]).colors == colors
  end

  @tag verifies: "context-schemas"
  test "a context carries each slot's schema; label/3 and unit/3 read it, or fall back" do
    schema =
      Macaw.Data.Schema.new!(%{
        "p50" => %{type: :number, unit: "ms", label: "Median"},
        "host" => %{type: :category}
      })

    assert context().schemas == %{}
    ctx = context(schemas: %{"rows" => schema})
    assert ctx.schemas == %{"rows" => schema}

    assert {Context.label(ctx, "rows", "p50"), Context.unit(ctx, "rows", "p50")} ==
             {"Median", "ms"}

    assert {Context.label(ctx, "rows", "host"), Context.unit(ctx, "rows", "host")} ==
             {"host", nil}

    # A field the schema lacks, and a slot with no schema: the name, and no unit.
    assert {Context.label(ctx, "rows", "zone"), Context.unit(ctx, "rows", "zone")} ==
             {"zone", nil}

    assert {Context.label(ctx, "other", "p50"), Context.unit(ctx, "other", "p50")} == {"p50", nil}

    assert {:error, faults} =
             Context.new(
               mode: :live,
               instance: "c1",
               size: {1, 1},
               now: @now,
               schemas: %{"" => schema, "a" => %{"p50" => %{type: :number}}}
             )

    assert Enum.sort(faults) == [{[:schemas, ""], :bad_name}, {[:schemas, "a"], :not_a_schema}]

    assert {:error, [{[:schemas], :not_a_map}]} =
             Context.new(mode: :live, instance: "c1", size: {1, 1}, now: @now, schemas: [])
  end

  @tag verifies: "context-bindings"
  test "field/3 answers a role's field, a many role's fields, and nil for an absent slot or role" do
    ctx = context(bindings: %{"points" => %{"x" => "t", "y" => ["in", "out"]}})
    assert Context.field(ctx, "points", "x") == "t"
    assert Context.field(ctx, "points", "y") == ["in", "out"]
    assert Context.field(ctx, "points", "label") == nil
    assert Context.field(ctx, "labels", "x") == nil
    assert Context.field(context(), "points", "x") == nil

    # The host computes the bindings with Slot.resolve/3: an unbound window role reads the
    # window field, an unbound optional role is absent.
    {:ok, slot} =
      Macaw.Component.Slot.new(%{
        requires: %{
          "x" => %{type: :time, window: true},
          "y" => %{type: :number, many: true},
          "label" => %{type: :text, optional: true}
        }
      })

    schema = Macaw.Data.Schema.new!(%{t: %{type: :time}, in: %{type: :number}})
    {:ok, resolved} = Macaw.Component.Slot.resolve(slot, schema, %{"y" => [:in]})
    ctx = context(bindings: %{"points" => resolved})
    assert Context.field(ctx, "points", "x") == "t"
    assert Context.field(ctx, "points", "y") == ["in"]
    assert Context.field(ctx, "points", "label") == nil
  end

  @tag verifies: "context-helpers"
  test "heading/2 counts from the context's level and stops at h6; id/2 prefixes the instance" do
    assert Context.heading(context(heading_level: 1), 0) == "h1"
    assert Context.heading(context(heading_level: 3), 2) == "h5"
    assert Context.heading(context(heading_level: 5), 4) == "h6"
    assert Context.id(context(), "row-7") == "c1-row-7"
    assert Context.id(context(instance: "c2"), "row-7") == "c2-row-7"
    assert_raise ArgumentError, fn -> Context.id(context(), "a b") end
    assert_raise ArgumentError, fn -> Context.id(context(), "") end
  end

  @tag verifies: "modes-table"
  test "all/0 is the four in order, and allows?/2 answers the table" do
    assert Mode.all() == [:live, :socketless, :neutral, :print]

    assert Mode.features() ==
             [:canvas, :hooks, :scripts, :tokens, :live_regions, :per_viewer, :events]

    for feature <- Mode.features() do
      assert Mode.allows?(:live, feature)
      assert Mode.allows?(:socketless, feature) == (feature != :canvas)
      refute Mode.allows?(:neutral, feature)
      refute Mode.allows?(:print, feature)
    end

    # The mode and the feature are the contract: an unknown one is a wrong call. (They
    # arrive at runtime, so the type checker can't see them.)
    [paper, sound] = Enum.shuffle([:paper]) ++ Enum.shuffle([:sound])
    assert_raise FunctionClauseError, fn -> Mode.allows?(paper, :hooks) end
    assert_raise FunctionClauseError, fn -> Mode.allows?(:live, sound) end
  end

  @tag verifies: "drawn-stylesheet"
  test "the notices' stylesheet styles every class a notice emits, in the theme's colors only" do
    assert Drawn.stylesheet_path() == "priv/static/macaw_component/drawn.css"
    assert Drawn.stylesheet_url() == "/macaw_component/drawn.css"
    css = File.read!(Path.join(Application.app_dir(:macaw_component), Drawn.stylesheet_path()))

    classes =
      for state <- Drawn.all(),
          html = state |> Drawn.render(nil) |> Phoenix.HTML.safe_to_string(),
          [_, list] <- Regex.scan(~r/class="([^"]+)"/, html),
          class <- String.split(list),
          uniq: true,
          do: class

    assert "mw-glyph-cross" in classes and "mw-drawn-no-data" in classes

    for class <- classes,
        do: assert(css =~ ~r/\.#{class}[\s,{]/, "no rule for .#{class}")

    refute css =~ "url("
    refute css =~ "@import"

    # Every color is the theme's property: a literal only as a var()'s fallback, or the
    # system colors under forced-colors.
    for [_, property, value] <-
          Regex.scan(~r/([a-z-]*color|border-inline-start):\s*([^;]+);/, css),
        value not in ["currentColor", "CanvasText"],
        do:
          assert(value =~ ~r/var\(--mw-[a-z-]+/, "#{property}: #{value} is not a theme property")
  end

  @tag verifies: "drawn-states"
  test "the eight states in precedence; every state but live has a role, a glyph and words" do
    assert Drawn.all() == [:crashed, :down, :invalid, :loading, :no_data, :stale, :capped, :live]
    assert Drawn.pick([]) == :live
    assert Drawn.pick([:live, :capped]) == :capped
    assert Drawn.pick([:stale, :loading, :no_data]) == :loading
    assert Drawn.pick([:capped, :crashed]) == :crashed
    [busy] = Enum.shuffle([:busy])
    assert_raise FunctionClauseError, fn -> Drawn.pick([busy]) end
    assert_raise FunctionClauseError, fn -> Drawn.role(busy) end
    assert_raise FunctionClauseError, fn -> Drawn.words(busy) end

    roles = for s <- Drawn.all(), into: %{}, do: {s, Drawn.role(s)}

    assert roles == %{
             crashed: :bad,
             down: :bad,
             invalid: :warning,
             stale: :warning,
             loading: :info,
             capped: :info,
             no_data: :neutral,
             live: nil
           }

    for state <- Drawn.all() -- [:live] do
      {:ok, cue} = Macaw.Layers.Theme.cue(Drawn.role(state))
      assert Drawn.glyph(state) == cue.glyph
      assert is_binary(Drawn.words(state)) and Drawn.words(state) != ""

      html = state |> Drawn.render(context()) |> Phoenix.HTML.safe_to_string()

      assert html =~
               state
               |> Drawn.words()
               |> Phoenix.HTML.html_escape()
               |> Phoenix.HTML.safe_to_string()

      assert html =~ ~s(data-mw-drawn="#{state}")
      refute html =~ "aria-live"
      refute html =~ ~r/role="(status|alert|log)"/
    end

    assert {Drawn.glyph(:live), Drawn.words(:live)} == {nil, nil}
    assert Phoenix.HTML.safe_to_string(Drawn.render(:live, context())) == ""
  end

  @tag verifies: "contained-transitions"
  test "a contained value moves through its transitions; the dispatchers refuse a pure component" do
    delivery = Delivery.new!([%{t: 1}])
    value = Component.init(Scene, %{"zoom" => 1}, context())
    assert value.instance == "c1"
    value = Component.delivery(Scene, value, "frames", delivery)
    assert value.slots == %{"frames" => delivery}
    value = Component.size(Scene, value, {320, 200})
    assert value.size == {320, 200}
    value = Component.bound(Scene, value, "zoom", 2)
    assert value.settings == %{"zoom" => 2}

    # Pure: equal inputs, equal values.
    assert Component.init(Scene, %{"zoom" => 1}, context()) ==
             Component.init(Scene, %{"zoom" => 1}, context())

    for call <- [
          fn -> Component.init(Cards, %{}, context()) end,
          fn -> Component.delivery(Cards, %{}, "items", delivery) end,
          fn -> Component.size(Cards, %{}, {1, 1}) end,
          fn -> Component.bound(Cards, %{}, "bins", 2) end
        ] do
      assert_raise ArgumentError, ~r/not a contained component/, call
    end
  end

  @tag verifies: "client-names"
  test "the client protocols' fixed names" do
    assert Client.announcer_ids() == %{
             polite: "mw-announcer-polite",
             assertive: "mw-announcer-assertive"
           }

    assert Client.announce_event() == "macaw:announce"
    assert Client.bus_name() == "MacawBus"
  end

  @tag verifies: "client-links"
  test "an event link: the builder's href in socketless, nil everywhere else" do
    test = self()

    link = fn event ->
      send(test, {:asked, event})
      if event.name == "sort", do: "/status?sort=" <> event.value["sort"], else: nil
    end

    socketless = context(mode: :socketless, link: link)

    assert Client.link(socketless, "sort", value: %{"sort" => "p50"}) == "/status?sort=p50"

    assert_received {:asked,
                     %{instance: instance, name: "sort", value: %{"sort" => "p50"}, identity: nil}}

    assert instance == socketless.instance

    # The terms reach the builder as they are: an identity's DateTime stays one.
    t = ~U[2026-11-11 10:00:00.250Z]
    assert Client.link(socketless, "select", identity: %{"t" => t}) == nil
    assert_received {:asked, %{name: "select", identity: %{"t" => ^t}, value: nil}}

    # Only socketless links; with no builder, none.
    for mode <- [:live, :neutral, :print] do
      assert Client.link(context(mode: mode, link: link), "sort", value: %{"sort" => "p50"}) ==
               nil
    end

    refute_received {:asked, _event}
    assert Client.link(context(mode: :socketless), "sort", value: %{"sort" => "p50"}) == nil

    # A link that isn't a function of one argument is refused by the context.
    for bad <- [fn -> "/" end, "/status", :link] do
      assert {:error, [{[:link], :not_a_function}]} =
               Context.new(
                 mode: :socketless,
                 instance: "t",
                 size: {1, 1},
                 now: ~U[2026-11-11 00:00:00Z],
                 link: bad
               )
    end

    # A builder answering anything but a string or nil is the host's bug: a wrong call.
    broken = context(mode: :socketless, link: fn _event -> 7 end)
    assert_raise FunctionClauseError, fn -> Client.link(broken, "sort", value: "p50") end
    assert_raise ArgumentError, fn -> Client.link(socketless, "sort", bogus: 1) end
  end

  @tag verifies: "client-events"
  test "the event wire: phx-click and one JSON payload where events work, nothing elsewhere" do
    assert {Client.event_name(), Client.event_attribute()} == {"mw-event", "phx-value-mw"}

    identity = %{"hostName" => "api", "port" => 443}
    value = %{"sort" => "p50", "order" => "desc", "by" => [1, 2.5, true, nil]}

    for mode <- [:live, :socketless] do
      assert [{"phx-click", "mw-event"}, {"phx-value-mw", json}] =
               Client.event(context(mode: mode), "sort", value: value, identity: identity)

      # Names keep their case and a map value its shape.
      assert JSON.decode!(json) == %{
               "instance" => "c1",
               "name" => "sort",
               "value" => value,
               "identity" => identity
             }

      assert [_, {_, bare}] = Client.event(context(mode: mode), "open")
      assert JSON.decode!(bare) == %{"instance" => "c1", "name" => "open"}
      assert Mode.allows?(mode, :events)
    end

    for mode <- [:neutral, :print] do
      assert Client.event(context(mode: mode), "sort", value: "p50") == []
      refute Mode.allows?(mode, :events)
    end

    # A component hands the wire its terms: a DateTime is written in UTC, from any zone,
    # keeping its precision; in a value, a list, a map and an identity alike.
    paris = %DateTime{
      year: 2026,
      month: 11,
      day: 10,
      hour: 13,
      minute: 0,
      second: 0,
      microsecond: {120_000, 3},
      time_zone: "Europe/Paris",
      zone_abbr: "CET",
      utc_offset: 3600,
      std_offset: 0
    }

    utc = ~U[2026-11-10 11:00:00Z]

    [_, {_, json}] =
      Client.event(context(), "brush",
        value: %{"from" => utc, "to" => paris, "marks" => [utc]},
        identity: %{"t" => paris}
      )

    assert JSON.decode!(json) == %{
             "instance" => "c1",
             "name" => "brush",
             "value" => %{
               "from" => "2026-11-10T11:00:00Z",
               "to" => "2026-11-10T12:00:00.120Z",
               "marks" => ["2026-11-10T11:00:00Z"]
             },
             "identity" => %{"t" => "2026-11-10T12:00:00.120Z"}
           }

    # A point as [lon, lat], a literal color as its CSS hex.
    red = Macaw.Layers.Color.parse!("#ff000080")
    [_, {_, json}] = Client.event(context(), "pick", value: %{"at" => {-73.5, 45.5}, "c" => red})
    assert JSON.decode!(json)["value"] == %{"at" => [-73.5, 45.5], "c" => "#ff000080"}

    # Another struct or an atom is the function's contract: a wrong call. (Built at
    # runtime, so the type checker can't see it.)
    [date, atom] = Enum.shuffle([~D[2026-11-10]]) ++ Enum.shuffle([:p50])
    [empty] = Enum.shuffle([""])
    [theme, point] = Enum.shuffle([{:color, "accent"}]) ++ Enum.shuffle([{-73.5, 45.5}])

    for bad <- [
          [value: date],
          [value: atom],
          [value: %{atom => 1}],
          [identity: %{"a" => [1]}],
          [identity: %{"a" => date}],
          [value: theme],
          [identity: %{"at" => point}]
        ] do
      assert_raise FunctionClauseError, fn -> Client.event(context(), "sort", bad) end
    end

    assert_raise FunctionClauseError, fn -> Client.event(context(), empty) end
    assert_raise ArgumentError, fn -> Client.event(context(), "sort", target: "x") end
  end

  # event/3's attributes as a component's markup holds them.
  defp rendered(attrs),
    do: attrs |> Phoenix.HTML.attributes_escape() |> Phoenix.HTML.safe_to_string()

  # A DateTime at `unix` microseconds, in a zone `offset` seconds east of UTC, written to
  # `precision` digits: the wire writes each in UTC.
  defp at_offset(unix, offset, precision) do
    {:ok, utc} = DateTime.from_unix(unix, :microsecond)
    {us, _} = utc.microsecond
    utc = %{utc | microsecond: {us, precision}}

    if offset == 0 do
      utc
    else
      local = NaiveDateTime.add(DateTime.to_naive(utc), offset)

      %DateTime{
        year: local.year,
        month: local.month,
        day: local.day,
        hour: local.hour,
        minute: local.minute,
        second: local.second,
        microsecond: {us, precision},
        time_zone: "Etc/Test",
        zone_abbr: "TST",
        utc_offset: offset,
        std_offset: 0
      }
    end
  end

  defp wire_time do
    gen(
      all(
        unix <- integer(0..4_102_444_800_000_000),
        offset <- member_of([0, 0, 3600, -18_000, 19_800]),
        precision <- integer(0..6)
      ),
      do: at_offset(unix, offset, precision)
    )
  end

  # Strings with the characters HTML and JSON escape, and some that neither does.
  defp wire_string,
    do:
      one_of([
        string(:printable, max_length: 8),
        member_of(["", "a<b", ~s(say "hi"), "x & y", "it's", "\\", "\n", "é", "😀", "</td>"])
      ])

  defp wire_scalar,
    do:
      one_of([
        wire_string(),
        integer(),
        float(),
        boolean(),
        constant(nil),
        wire_time()
      ])

  defp wire_value do
    leaf =
      one_of([
        wire_scalar(),
        tuple({float(), float()}),
        tuple({integer(-180..180), integer(-90..90)}),
        map(tuple({integer(0..255), integer(0..255), integer(0..255)}), fn {r, g, b} ->
          %Macaw.Layers.Color{r: r * 1.0, g: g * 1.0, b: b * 1.0, opacity: 1.0}
        end)
      ])

    tree(leaf, fn child ->
      one_of([list_of(child, max_length: 4), map_of(wire_string(), child, max_length: 4)])
    end)
  end

  # An identity map, now and then past 32 keys, where a map is no longer kept sorted.
  defp wire_identity,
    do:
      one_of([
        map_of(wire_string(), wire_scalar(), max_length: 4),
        map_of(string(:alphanumeric, min_length: 1), wire_scalar(),
          min_length: 33,
          max_length: 40
        )
      ])

  @tag verifies: "client-row-events"
  property "client-row-events: a row's attributes are event/3's bytes for any value and identity" do
    check all(
            mode <- member_of(Mode.all()),
            instance <- string([?a..?z, ?0..?9, ?-, ?_], min_length: 1, max_length: 12),
            name <- one_of([wire_string() |> filter(&(&1 != "")), constant("select")]),
            value <- one_of([constant(:none), wire_value()]),
            identity <- one_of([constant(:none), wire_identity()]),
            flipped <- boolean()
          ) do
      ctx = context(mode: mode, instance: instance)
      given = [value: value, identity: identity] |> Enum.reject(&(elem(&1, 1) == :none))
      opts = if flipped, do: Enum.reverse(given), else: given
      events = Client.events(ctx, name)

      assert IO.iodata_to_binary(Client.row_event(events, opts)) ==
               rendered(Client.event(ctx, name, opts))
    end
  end

  @tag verifies: "client-row-events"
  test "client-row-events: a builder per render, a row's iodata, inert where events don't work, and event/3's wrong calls" do
    events = Client.events(context(), "select")
    row = Client.row_event(events, value: "p50", identity: %{"host" => "api"})

    assert IO.iodata_to_binary(row) ==
             rendered(
               Client.event(context(), "select", value: "p50", identity: %{"host" => "api"})
             )

    # One builder serves every row of the render.
    for host <- ["a", "b<c"] do
      assert IO.iodata_to_binary(Client.row_event(events, identity: %{"host" => host})) ==
               rendered(Client.event(context(), "select", identity: %{"host" => host}))
    end

    for mode <- [:neutral, :print] do
      assert context(mode: mode) |> Client.events("select") |> Client.row_event(value: "p50") ==
               []
    end

    # The wrong calls event/3 refuses, refused too. (Built at runtime, so the type checker
    # can't see them.)
    [date, atom] = Enum.shuffle([~D[2026-11-10]]) ++ Enum.shuffle([:p50])
    [empty] = Enum.shuffle([""])
    [theme, point] = Enum.shuffle([{:color, "accent"}]) ++ Enum.shuffle([{-73.5, 45.5}])

    for bad <- [
          [value: date],
          [value: atom],
          [value: %{atom => 1}],
          [identity: %{"a" => [1]}],
          [identity: %{"a" => date}],
          [identity: %{atom => 1}],
          [identity: [1]],
          [value: theme],
          [identity: %{"at" => point}],
          [target: "x"],
          [value: 1, value: 2]
        ] do
      assert_raise FunctionClauseError, fn -> Client.row_event(events, bad) end
    end

    assert_raise FunctionClauseError, fn -> Client.events(context(), empty) end
    assert_raise FunctionClauseError, fn -> Client.events(context(), atom) end
  end

  @tag verifies: "client-row-events-cost"
  test "client-row-events-cost: 1,000 rows cost a fraction of event/3's" do
    ctx = context(instance: "status-table")
    hosts = for i <- 1..1000, do: "host-#{i}"

    {old, old_rows} =
      Work.gate(fn ->
        for h <- hosts,
            do: rendered(Client.event(ctx, "select", value: h, identity: %{"host" => h}))
      end)

    {new, new_rows} =
      Work.gate(fn ->
        events = Client.events(ctx, "select")
        for h <- hosts, do: Client.row_event(events, value: h, identity: %{"host" => h})
      end)

    assert IO.iodata_to_binary(new_rows) == IO.iodata_to_binary(old_rows)

    # Counted 2026-11-18 (#80): 1,000 rows each with a string value and a one-key
    # identity, 109,771 reductions as row_event/2's iodata, 377,690 as event/3's
    # attributes rendered to a string. A third leaves room for the runtime's drift.
    assert new <= 130_000, "1,000 rows: #{new} reductions"
    assert new * 3 <= old, "1,000 rows: #{new} reductions, event/3 #{old}"
  end

  # A scalar given as its term or as its row_scalar/1 token, chosen per place.
  defp tokened(scalar, true), do: Client.row_scalar(scalar)
  defp tokened(scalar, false), do: scalar

  @tag verifies: "client-row-scalar"
  property "client-row-scalar: a token in value or identity renders the bytes of its term" do
    check all(
            mode <- member_of(Mode.all()),
            name <- one_of([wire_string() |> filter(&(&1 != "")), constant("select")]),
            value <- one_of([constant(:none), wire_scalar()]),
            identity <- one_of([constant(:none), wire_identity()]),
            tokens <- list_of(boolean(), length: 41),
            flipped <- boolean()
          ) do
      ctx = context(mode: mode)
      [value_token | identity_tokens] = tokens
      terms = [value: value, identity: identity] |> Enum.reject(&(elem(&1, 1) == :none))

      given =
        Enum.map(terms, fn
          {:value, v} ->
            {:value, tokened(v, value_token)}

          {:identity, id} ->
            {:identity,
             id
             |> Enum.zip(identity_tokens)
             |> Map.new(fn {{f, v}, token} -> {f, tokened(v, token)} end)}
        end)

      opts = if flipped, do: Enum.reverse(given), else: given
      events = Client.events(ctx, name)

      assert IO.iodata_to_binary(Client.row_event(events, opts)) ==
               IO.iodata_to_binary(Client.row_event(events, terms))
    end
  end

  @tag verifies: "client-row-scalar"
  test "client-row-scalar: a row's value as its identity, encoded once; what isn't a scalar is a wrong call" do
    events = Client.events(context(), "select")
    t = ~U[2026-11-10 11:00:00.123456Z]
    s = Client.row_scalar(t)

    assert IO.iodata_to_binary(Client.row_event(events, value: s, identity: %{"t" => s})) ==
             rendered(Client.event(context(), "select", value: t, identity: %{"t" => t}))

    assert IO.iodata_to_binary(Client.row_event(events, identity: %{"t" => s, "h" => "a<b"})) ==
             rendered(Client.event(context(), "select", identity: %{"t" => t, "h" => "a<b"}))

    # An inert builder answers no attributes, token or not.
    assert context(mode: :print) |> Client.events("select") |> Client.row_event(value: s) == []

    # Built at runtime, so the type checker can't see them.
    [date, atom, list, map] = Enum.shuffle([~D[2026-11-10]]) ++ [:p50, [1], %{"a" => 1}]
    [point] = Enum.shuffle([{-73.5, 45.5}])

    for bad <- [date, atom, list, map, point, s] do
      assert_raise FunctionClauseError, fn -> Client.row_scalar(bad) end
    end

    # A token is a row's value or an identity's value, never nested in a value.
    for bad <- [[value: [s]], [value: %{"t" => s}]] do
      assert_raise FunctionClauseError, fn -> Client.row_event(events, bad) end
    end

    assert_raise FunctionClauseError, fn -> Client.event(context(), "select", value: s) end
  end

  @tag verifies: "client-row-scalar-cost"
  test "client-row-scalar-cost: 1,000 rows whose value is their time identity, the time encoded once" do
    events = Client.events(context(instance: "status-table"), "select")
    base = ~U[2026-11-10 00:00:00.000000Z]
    times = for i <- 1..1000, do: DateTime.add(base, i * 61_001, :millisecond)

    {term, term_rows} =
      Work.gate(fn ->
        for t <- times, do: Client.row_event(events, value: t, identity: %{"t" => t})
      end)

    {token, token_rows} =
      Work.gate(fn ->
        for t <- times do
          s = Client.row_scalar(t)
          Client.row_event(events, value: s, identity: %{"t" => s})
        end
      end)

    assert IO.iodata_to_binary(token_rows) == IO.iodata_to_binary(term_rows)

    # Counted 2026-11-18 (#91): 1,000 rows each with a DateTime value and a one-key
    # identity of the same time, 156,115 reductions by token, 268,223 by term (284,223
    # before #91 wrote an identity pair by pair). A token spells the time once per row.
    assert token <= 175_000, "1,000 rows by token: #{token} reductions"
    assert token * 3 <= term * 2, "1,000 rows: #{token} reductions by token, #{term} by term"
  end

  @tag verifies: "client-attributes"
  test "the client attributes are rendered from the declarations, and only from them" do
    {:ok, d} =
      Declarations.new(
        [
          announces: ["matches", ~s(say "hi" <b>)],
          local: %{"hover" => :time, "brush_band" => :window},
          events: ["open"],
          writes: %{"selection" => :identity}
        ],
        nil
      )

    html =
      IO.iodata_to_binary([
        ~s(<div phx-hook="Cards"),
        Phoenix.HTML.attributes_escape(Client.attributes(d)) |> Phoenix.HTML.safe_to_string(),
        "></div>"
      ])

    [element] = html |> LazyHTML.from_fragment() |> LazyHTML.query("div") |> Enum.to_list()
    read = &(element |> LazyHTML.attribute(&1) |> hd() |> JSON.decode!())

    # Exactly the declared names: an event or a written state source is not among them.
    assert read.(Client.announces_attribute()) == ["matches", ~s(say "hi" <b>)]
    assert read.(Client.local_attribute()) == ["brush_band", "hover"]

    # A component that declares nothing hands the client empty lists, not missing ones.
    {:ok, none} = Declarations.new([], nil)
    assert Client.attributes(none) == [{"data-mw-announces", "[]"}, {"data-mw-local", "[]"}]

    # From a component's own declarations.
    {:ok, cards} = Component.declarations(Cards, %{})

    assert Client.attributes(cards) == [
             {"data-mw-announces", ~s(["opened"])},
             {"data-mw-local", "[]"}
           ]

    # A hook that emits reads its instance and its events, in declared order, besides.
    {:ok, emits} = Declarations.new([events: ["zoom", "brush"]], nil)

    assert Client.attributes(emits, context()) ==
             Client.attributes(emits) ++
               [
                 {"data-mw-instance", "c1"},
                 {"data-mw-events", ~s(["zoom","brush"])},
                 {"data-mw-requests", "[]"}
               ]

    assert {Client.instance_attribute(), Client.events_attribute(), Client.requests_attribute()} ==
             {"data-mw-instance", "data-mw-events", "data-mw-requests"}

    assert Client.attributes(none, context()) ==
             Client.attributes(none) ++
               [{"data-mw-instance", "c1"}, {"data-mw-events", "[]"}, {"data-mw-requests", "[]"}]

    # A hook that asks its value reads the requests, in declared order.
    {:ok, asks} = Declarations.new([isolation: :contained, requests: ["key", "arm"]], nil)

    assert List.last(Client.attributes(asks, context())) ==
             {"data-mw-requests", ~s(["key","arm"])}
  end

  @tag verifies: "client-module"
  test "the shared module is at its path and holds the protocols' names" do
    path = Application.app_dir(:macaw_component, Client.module_path())
    assert File.regular?(path)
    assert Client.module_path() == "priv/static" <> Client.module_url()
    text = File.read!(path)

    names =
      Map.values(Client.announcer_ids()) ++
        [
          Client.announce_event(),
          Client.bus_name(),
          Client.announces_attribute(),
          Client.local_attribute(),
          Client.instance_attribute(),
          Client.events_attribute(),
          Client.event_name()
        ]

    for name <- names, do: assert(text =~ "'#{name}'", "#{name} is not in the module")

    # No import of anything else, and the refusals of undeclared names.
    refute text =~ ~r/^\s*import\s/m
    assert text =~ "declared(el, ANNOUNCES_ATTRIBUTE).includes(detail.name)"
    assert text =~ "is not declared in local by this component"

    # emit is exported, sends the one event with its payload under the attribute's param,
    # and refuses an undeclared event.
    "phx-value-" <> param = Client.event_attribute()
    assert text =~ "export function emit(hook, name, { value, identity } = {})"
    assert text =~ "const EVENT_PARAM = '#{param}';"
    assert text =~ "hook.pushEvent(EVENT_NAME, { [EVENT_PARAM]: JSON.stringify(payload) })"
    assert text =~ "declared(el, EVENTS_ATTRIBUTE).includes(name)"
    assert text =~ "is not declared in events by this component"
  end

  @tag verifies: "client-requests"
  test "client-requests: request, onAnswer and reportSize carry the wire's names and refuse what isn't declared" do
    text = File.read!(Application.app_dir(:macaw_component, Client.module_path()))

    # The names are Client's, each once in the module, and in its frozen names.
    for {const, name, key} <- [
          {"REQUESTS_ATTRIBUTE", Client.requests_attribute(), "requestsAttribute"},
          {"REQUEST_EVENT", Client.request_event(), "requestEvent"},
          {"ANSWER_EVENT", Client.answer_event(), "answerEvent"},
          {"SIZE_EVENT", Client.size_event(), "sizeEvent"}
        ] do
      assert text =~ "const #{const} = '#{name}';"
      assert text =~ "  #{key}: #{const},"
    end

    assert {Client.request_event(), Client.answer_event(), Client.size_event()} ==
             {"mw-request", "mw:answer", "macaw:size"}

    # request pushes {instance, name, payload} on the request event, a declared name only.
    assert text =~ "export function request(hook, name, payload = null)"

    assert text =~
             "hook.pushEvent(REQUEST_EVENT, { instance: instanceOf(el, 'request'), name, payload })"

    assert text =~ "declared(el, REQUESTS_ATTRIBUTE).includes(name)"
    assert text =~ "is not declared in requests by this component"

    # onAnswer keeps its own instance's answers to its name, and answers its own removal.
    assert text =~ "export function onAnswer(hook, name, callback)"
    assert text =~ "hook.handleEvent(ANSWER_EVENT,"
    assert text =~ "pushed.instance === instance && pushed.name === name"
    assert text =~ "callback(pushed.answer)"
    assert text =~ "return () => hook.removeHandleEvent(ref);"

    # reportSize dispatches the size event, bubbling, with the ratio; a bad size throws.
    assert text =~ "export function pixelRatio()"
    assert text =~ "export function reportSize(el, { width, height, ratio = pixelRatio() } = {})"

    assert text =~
             "new CustomEvent(SIZE_EVENT, { detail: { width, height, ratio }, bubbles: true })"

    assert text =~ "if (!positive(width) || !positive(height))"
    assert text =~ "if (!positive(ratio)) throw new TypeError"
    assert text =~ "Number.isFinite(value) && value > 0"
  end

  @tag verifies: "client-package"
  test "the package ships priv/static" do
    files = Mix.Project.config()[:package][:files]
    assert "priv" in files or "priv/static" in files
  end
end
