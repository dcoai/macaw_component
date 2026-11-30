defmodule Macaw.Component.ConformanceTest do
  # The conformance kit (spec/04 §1–3) and, through it, the kinds' output rules and the
  # rendering rules (spec/02 §4, §5).
  use ExUnit.Case, async: true

  alias Macaw.Component.Conformance

  doctest Conformance
  alias Macaw.Component.Test.{Broken, Honest, Optional, Ordered}
  alias Macaw.Data.Delivery

  @now ~U[2026-10-28 12:00:00Z]
  @sections Delivery.new!([%{title: "One"}, %{title: "Two"}])
  @prose [fixtures: [%{deliveries: %{"sections" => @sections}, events: ["open"]}], now: @now]

  @honest [
    {Honest.Prose, @prose},
    {Honest.Menu, [now: @now]},
    {Honest.Field, [now: @now]},
    {Honest.Tabs, [now: @now]},
    {Honest.Swatch, [now: @now]},
    {Honest.Scene, [now: @now, fixtures: [%{deliveries: %{"frames" => @sections}}]]},
    {Honest.Glide,
     [now: @now, fixtures: [%{deliveries: %{"rows" => @sections}, requests: %{"key" => "next"}}]]},
    {Honest.Strip, [now: @now]},
    {Honest.Stat, [now: @now, fixtures: [%{}, %{settings: %{"places" => 0, "label" => "Sum"}}]]},
    {Honest.Selecting,
     [
       now: @now,
       fixtures: [
         %{
           deliveries: %{"points" => Delivery.new!([%{name: "a"}, %{name: "b"}])},
           bindings: %{"points" => %{"label" => "name"}}
         }
       ]
     ]}
  ]

  @points Delivery.new!([%{name: "a", v: 1, w: 2}, %{name: "b", v: 3, w: nil}])
  @bound [
    fixtures: [
      %{
        deliveries: %{"points" => @points},
        bindings: %{"points" => %{"label" => "name", "values" => ["v", "w"]}}
      }
    ],
    now: @now
  ]

  defp broken(flaw, check),
    do: Conformance.check(check, Broken, fixtures: [%{settings: %{"flaw" => flaw}}], now: @now)

  defp whats(findings), do: for({_check, {_where, what}} <- findings, do: what)

  defp finds?(flaw, check, pattern) do
    findings = broken(flaw, check)

    assert Enum.any?(whats(findings), pattern),
           "#{flaw} should fail #{check}: #{inspect(findings)}"

    findings
  end

  @tag verifies: "kit-layers"
  test "honest components pass every check; check/3 is one check's, check/2 all of them" do
    assert Conformance.checks() ==
             [
               :declarations,
               :kinds,
               :modes,
               :delivery,
               :headings,
               :names,
               :keyboard,
               :colors,
               :ids,
               :drawn,
               :budget,
               :order,
               :contained,
               :bindings,
               :context,
               :selection,
               :prepared,
               :held
             ]

    assert Conformance.check_sets() == [:visual]
    [set] = Enum.shuffle([:audio])
    assert Conformance.checks(set) == {:error, [{[], {:enum, [:visual]}}]}
    assert {:ok, [_ | _]} = Conformance.checks(:visual)

    for {component, opts} <- @honest do
      assert Conformance.check(component, opts) == [], inspect(component)

      for check <- Conformance.checks(),
          do: assert(Conformance.check(check, component, opts) == [])
    end

    assert broken("none", :kinds) == []

    all =
      Conformance.check(Broken,
        fixtures: [%{settings: %{"flaw" => "style_attribute"}}],
        now: @now
      )

    assert all != [] and Enum.all?(all, &match?({:delivery, _}, &1))
  end

  @tag verifies: "kit-layers"
  test "every finding formats as a line naming its check and where" do
    for flaw <- Broken.flaws(),
        finding <-
          Conformance.check(Broken, fixtures: [%{settings: %{"flaw" => flaw}}], now: @now) do
      line = Conformance.format(finding)
      refute String.contains?(line, "\n")
      assert String.starts_with?(line, Atom.to_string(elem(finding, 0)) <> " (fixture 1")
    end

    assert Conformance.format(
             {:delivery, {{"fixture 1", :content, :live}, {:style_attribute, "p(3)"}}}
           ) ==
             "delivery (fixture 1, :content, live): p(3) has a style attribute"
  end

  @tag verifies: "kit-use"
  test "use writes one test per check into a describe block" do
    mod = Module.concat(__MODULE__, "Used#{System.unique_integer([:positive])}")

    Code.compile_quoted(
      quote do
        defmodule unquote(mod) do
          use ExUnit.Case, register: false

          use Macaw.Component.Conformance,
            component: Macaw.Component.Test.Honest.Menu,
            now: ~U[2026-10-28 12:00:00Z]
        end
      end
    )

    names =
      for %{name: name, tags: %{describe: describe}} <- mod.__ex_unit__().tests,
          do: {describe, name}

    assert Enum.sort(names) ==
             Enum.sort(
               for check <- Conformance.checks(),
                   do:
                     {"Macaw.Component.Test.Honest.Menu conforms",
                      :"test Macaw.Component.Test.Honest.Menu conforms #{check}"}
             )
  end

  @tag verifies: "kit-use"
  test "use refuses a missing component and an unknown option; check refuses unknowns" do
    assert_raise ArgumentError, ~r/needs component:/, fn ->
      Code.compile_string(
        "defmodule KitNoComponent do\n use Macaw.Component.Conformance, now: nil\nend"
      )
    end

    assert_raise ArgumentError, ~r/unknown option :speed/, fn ->
      Code.compile_string(
        "defmodule KitBadOption do\n use Macaw.Component.Conformance, component: X, speed: 1\nend"
      )
    end

    [check, option, set] =
      Enum.shuffle([:loudness]) ++ Enum.shuffle([:speed]) ++ Enum.shuffle([:audio])

    # The kit's misuse is a finding by option path, every one, before anything renders.
    kit = &{:kit, {{"options", nil, nil}, &1}}

    assert [{:kit, {{"options", nil, nil}, {[:check], {:enum, all}}}}] =
             Conformance.check(check, Honest.Menu, [])

    assert :kinds in all and :image in all

    assert Conformance.check(Honest.Menu, [{option, 1}]) == [kit.({[option], :unknown_key})]

    assert Conformance.check(Honest.Menu, check_sets: [:visual, set]) ==
             [kit.({[:check_sets, 1], {:enum, [:visual]}})]

    assert Conformance.check(:kinds, String, []) == [kit.({[:component], :not_a_component})]

    assert Conformance.check(check, String, [{option, 1}]) == [
             kit.({[:check], {:enum, all}}),
             kit.({[:component], :not_a_component}),
             kit.({[option], :unknown_key})
           ]

    assert Conformance.format(kit.({[:component], :not_a_component})) ==
             "kit: component: is not a component: it doesn't use Macaw.Component"

    assert Conformance.format(kit.({[option], :unknown_key})) ==
             "kit: speed: is not a key of this node"
  end

  defp optional(reads),
    do: Conformance.check(:declarations, Optional, fixtures: [%{settings: %{"reads" => reads}}])

  @tag verifies: "kit-checks"
  test "the bindable probe reaches a parameter with a nil default" do
    for name <- ~w(low note tone) do
      assert Enum.any?(whats(optional(name)), &match?({:reads_bindable, ^name}, &1)),
             "reading #{name} should fail :declarations: #{inspect(optional(name))}"
    end

    assert optional("") == []
  end

  @tag verifies: "kit-checks"
  test "each check is failed by a component built to break it, naming the rule" do
    finds?("impure", :declarations, &(&1 == :impure))
    finds?("reads_bindable", :declarations, &match?({:reads_bindable, "mood"}, &1))

    finds?("bad_action", :declarations, fn what ->
      match?({:declarations, [{[:actions, 0, :set], {:not_bindable, "flaw"}}]}, what)
    end)

    finds?("canvas", :modes, &(&1 == :canvas))
    finds?("wire_everywhere", :modes, &match?({:event_wire, _}, &1))
    finds?("undeclared_wire", :declarations, &match?({:undeclared_event, "ghost"}, &1))

    assert Enum.uniq(whats(broken("foreign_wire", :declarations))) == [
             {:foreign_instance, "other"}
           ]

    finds?("bad_wire", :declarations, &match?({:bad_event_payload, "nope"}, &1))
    finds?("empty", :modes, &(&1 == :empty))
    finds?("hook_everywhere", :modes, &match?({:hook, _}, &1))
    finds?("script_everywhere", :modes, &match?({:script, _}, &1))
    finds?("live_region", :modes, &match?({:live_region, _}, &1))
    finds?("token", :modes, &match?({:token, _}, &1))
    finds?("fixed_heading", :headings, &match?({:not_from_context, _, _}, &1))
    finds?("top_h3", :headings, &match?({:top_heading, 2, 3}, &1))
    finds?("positive_tabindex", :keyboard, &match?({:positive_tabindex, _}, &1))
    finds?("composite_two_stops", :keyboard, &match?({:tab_stops, _, 2}, &1))
    finds?("menu_role", :keyboard, &match?({:menu_role, _}, &1))
    finds?("duplicate_id", :ids, &match?({:duplicate_id, "kit-a-d"}, &1))
    finds?("unstable_id", :ids, &match?({:unstable, _}, &1))
    finds?("unprefixed_id", :ids, &match?({:unprefixed, "fixed"}, &1))
    finds?("unprefixed_id", :ids, &match?({:shared_across_instances, "fixed"}, &1))

    assert Conformance.check(:contained, Broken.Scene, now: @now) ==
             [contained: {{"fixture 1", nil, nil}, :impure_value}]

    # Every check is failed by some flaw.
    for check <- Conformance.checks() do
      failed? =
        Conformance.check(check, Broken.Scene, now: @now) != [] or
          Conformance.check(check, Broken.Bound, @bound) != [] or
          Enum.any?(
            Broken.Prepared.flaws(),
            &(Conformance.check(check, Broken.Prepared,
                fixtures: [%{settings: %{"flaw" => &1}}],
                now: @now
              ) != [])
          ) or
          Enum.any?(Broken.flaws(), &(broken(&1, check) != []))

      assert failed?, "no broken component fails #{check}"
    end

    findings =
      Conformance.check(:declarations, Broken, fixtures: [%{events: ["ghost"]}], now: @now)

    assert {:undeclared_event, "ghost"} in whats(findings)

    findings =
      Conformance.check(:declarations, Broken,
        fixtures: [%{settings: %{"flaw" => "nope"}}],
        now: @now
      )

    assert [{:settings, _}] = whats(findings)
  end

  @tag verifies: "client-row-events-kit"
  test "client-row-events-kit: the :declarations check reads a row's wire as event/3's" do
    rows = [fixtures: [%{events: ["select"]}], now: @now]
    assert Conformance.check(Honest.Rows, rows) == []

    # Each flaw through row_event/2 is found as its event/3 twin is.
    for {wire, row} <- [{"undeclared_wire", "undeclared_rows"}, {"foreign_wire", "foreign_rows"}] do
      assert Enum.uniq(whats(broken(row, :declarations))) ==
               Enum.uniq(whats(broken(wire, :declarations)))

      assert broken(row, :declarations) != []
    end
  end

  @tag verifies: "kit-drawn-budget-contained"
  test "drawn states in every mode, budgets per slot and size, and contained values" do
    findings = broken("blank_drawn", :drawn)
    blank = for {:blank, state} <- whats(findings), do: state
    assert Enum.sort(Enum.uniq(blank)) == Enum.sort(Macaw.Component.Drawn.all() -- [:live])

    assert {{"fixture 1", :navigation, :print}, {:blank, :crashed}} in for(
             {:drawn, f} <- findings,
             do: f
           )

    findings = broken("bad_budget", :budget)
    assert length(findings) == 3
    assert {:bad_budget, "rows", {320, 200}, 0} in whats(findings)

    assert whats(broken("bad_order", :order)) ==
             [{:bad_order, "rows", [{"p50", :down}, {"p50", :asc}]}]

    assert broken("bad_budget", :order) == []

    assert Conformance.check(:contained, Broken, now: @now) == []
    assert Conformance.check(:contained, Honest.Scene, now: @now) == []
  end

  @tag verifies: "kit-contained-callbacks"
  test "kit-contained-callbacks: unpaired ticks, bad intervals, impure steps, unanswered requests" do
    where = {"fixture 1", nil, nil}

    assert Conformance.check(:contained, Broken.Ticks, now: @now) == [
             contained: {where, {:unpaired_tick, "tick_interval/1"}},
             contained: {where, {:unticked_clock, ["tick_interval/1"]}}
           ]

    callbacks = fn flaw ->
      Conformance.check(:contained, Broken.Callbacks,
        fixtures: [%{settings: %{"flaw" => flaw}}],
        now: @now
      )
    end

    requests = [
      contained: {where, {:bad_request, "arm", :armed}},
      contained: {where, {:impure_request, "key"}}
    ]

    assert callbacks.("interval") == [{:contained, {where, {:bad_tick_interval, 0}}} | requests]
    assert callbacks.("tick") == [{:contained, {where, :impure_tick}} | requests]
    assert callbacks.("init") == [{:contained, {where, :impure_init}} | requests]

    for {check, finding} <-
          callbacks.("interval") ++ Conformance.check(:contained, Broken.Ticks, now: @now) do
      assert Conformance.format({check, finding}) =~ ~r/\Acontained \(fixture 1\): \S/
    end

    fixtures = [%{deliveries: %{"rows" => @sections}, requests: %{"key" => "next"}}]
    assert Conformance.check(:contained, Honest.Glide, fixtures: fixtures, now: @now) == []
    assert Conformance.check(Honest.Glide, fixtures: fixtures, now: @now) == []
  end

  @tag verifies: "contained-segments-kit"
  test "contained-segments-kit: segments/1 must answer the drawing the socketless render carries" do
    where = {"fixture 1", nil, nil}

    segments = fn flaw ->
      Conformance.check(:contained, Broken.Segments,
        fixtures: [%{settings: %{"flaw" => flaw}}],
        now: @now
      )
    end

    assert [contained: {^where, {:bad_segments, [{[], {:type, :drawing}}]}}] = segments.("shape")
    assert [{:contained, {^where, :impure_segments}} | _] = segments.("impure")
    assert segments.("missing") == [contained: {where, {:no_stream, :content}}]
    assert segments.("token") == [contained: {where, {:stream_token, "d9", "d2"}}]

    assert segments.("keys") ==
             [contained: {where, {:stream_keys, ["marks", "axis"], ["axis", "marks"]}}]

    assert segments.("bytes") ==
             [
               contained: {where, {:stream_segment, "marks", :token}},
               contained: {where, {:stream_segment, "marks", :bytes}}
             ]

    for flaw <- ~w(shape impure missing token keys bytes),
        finding <- segments.(flaw) do
      assert Conformance.format(finding) =~ ~r/\Acontained \(fixture 1\): \S/
    end

    assert Conformance.check(:contained, Honest.Strip, now: @now) == []
    assert Conformance.check(Honest.Strip, now: @now) == []
  end

  @tag verifies: "kit-budget-ratio"
  test "kit-budget-ratio: a budget or reducer count that falls from ratio 1 to 2 is a budget finding naming the slot, size and both answers; ones that follow the ratio, or read only the size, pass" do
    findings = broken("falling_budget", :budget)
    assert length(findings) == 3

    for size <- [{320, 200}, {640, 400}, {1280, 800}],
        do: assert({:budget_falls, "rows", size, {20, 10}} in whats(findings))

    findings = broken("falling_reducer", :budget)
    assert length(findings) == 3
    assert {:reducer_falls, "rows", {640, 400}, {{"m4", 640}, {"m4", 320}}} in whats(findings)

    for finding <- broken("falling_budget", :budget) ++ findings,
        do: assert(Conformance.format(finding) =~ ~r/\Abudget \(fixture 1\): \S.*ratio 2/)

    # Following the ratio passes: a budget and an M4 count doubling at ratio 2, and
    # size-only arities, which answer the same at every ratio.
    assert broken("none", :budget) == []
    assert broken("bad_order", :budget) == []
    assert Conformance.check(:budget, Macaw.Component.Test.Dense, now: @now) == []

    line = [fixtures: [%{settings: %{"design" => %{"mark" => "line", "vars" => %{}}}}], now: @now]
    assert Conformance.check(:budget, Honest.Design, line) == []
    assert Conformance.check(:budget, Honest.Prose, @prose) == []
  end

  @tag verifies: "kit-reducer-variables"
  test "kit-reducer-variables: a bad reducer, faulting variables, bound qualified parameters, an honest document component" do
    findings = broken("bad_reducer", :budget)
    assert length(findings) == 3
    assert {:bad_reducer, "rows", {320, 200}, {"m4", 0}} in whats(findings)

    for finding <- findings,
        do: assert(Conformance.format(finding) =~ ~r/\Abudget \(fixture 1\): \S/)

    # Variables that fault are a declarations finding naming them.
    faulting =
      Conformance.check(:declarations, Macaw.Component.Test.Documents,
        fixtures: [%{settings: %{"answer" => {:ok, %{"x" => %{type: :number}}}}}],
        now: @now
      )

    assert whats(faulting) == [{:variables, [{["x"], :not_qualified}]}]

    # A document component: its reducer, its variables bound at their defaults, every check.
    vars = %{"threshold" => %{type: :number, default: 90}, "note" => %{type: :term}}
    design = %{"mark" => "line", "vars" => vars}

    fixtures = [
      %{settings: %{"design" => design}, deliveries: %{"rows" => @sections}},
      %{settings: %{"design" => %{design | "mark" => "sum"}, "vars.threshold" => 75}}
    ]

    assert Conformance.check(Honest.Design, fixtures: fixtures, now: @now) == []

    # The qualified parameters are bound: an impure bound/3 for one alone is found, and
    # a design without bindable variables binds none.
    impure = %{"design" => %{"limit" => %{type: :number, default: 1}}}

    assert Conformance.check(:contained, Broken.Design,
             fixtures: [%{settings: impure}],
             now: @now
           ) ==
             [contained: {{"fixture 1", nil, nil}, :impure_value}]

    unbindable = %{"design" => %{"limit" => %{type: :number}}}

    assert Conformance.check(:contained, Broken.Design,
             fixtures: [%{settings: unbindable}],
             now: @now
           ) == []
  end

  @tag verifies: "kit-context"

  test "kit-context: renders under ratio 2, reduced motion and German, a carried value, and the hook's attributes" do
    reduce = {:motion, :reduce}
    ratio = {:ratio, 2}
    german = {:locale, :german}

    assert {:blank_under, reduce} in whats(broken("blank_reduced", :context))
    assert Enum.uniq(whats(broken("blank_locale", :context))) == [{:blank_under, german}]
    refute Enum.any?(whats(broken("blank_reduced", :context)), &match?({_, ^ratio}, &1))
    assert Enum.uniq(whats(broken("unstable_ratio", :context))) == [{:unstable_under, ratio}]

    # A contained value carried impurely into either context.
    carried =
      Conformance.check(:context, Broken.Callbacks,
        fixtures: [%{settings: %{"flaw" => "init"}}],
        now: @now
      )

    assert whats(carried) ==
             [{:impure_carry, ratio}, {:impure_carry, reduce}, {:impure_carry, german}]

    for finding <- carried,
        do: assert(Conformance.format(finding) =~ ~r/\Acontext \(fixture 1\): \S/)

    # The attributes a hook reads: declared requests, the context's instance.
    assert {:undeclared_request, "ghost"} in whats(broken("undeclared_request", :declarations))
    assert {:foreign_instance, "other"} in whats(broken("foreign_instance", :declarations))
    assert {:bad_requests_attribute, "arm"} in whats(broken("bad_requests", :declarations))
    assert broken("none", :context) == []

    for {component, opts} <- @honest,
        do: assert(Conformance.check(:context, component, opts) == [])
  end

  @tag verifies: "kit-selection"
  test "kit-selection: a pure component renders under a selection, and as before under none" do
    points = Delivery.new!([%{name: "a"}, %{name: "b"}])
    fixture = %{deliveries: %{"points" => points}, bindings: %{"points" => %{"label" => "name"}}}
    check = &Conformance.check(:selection, &1, fixtures: [&2], now: @now)

    # One that draws the selection passes under the kit's selection and under a fixture's,
    # and every other check with it.
    assert check.(Honest.Selecting, fixture) == []
    assert Conformance.check(Honest.Selecting, fixtures: [fixture], now: @now) == []
    held = [%{fields: ["name"], value: "b"}]
    assert check.(Honest.Selecting, Map.put(fixture, :selection, held)) == []

    # The kit's selection, given none, holds the bound field's value in the first row, so
    # the selected path is drawn; a selection no row holds is drawn as given.
    first = {:selection, [%{fields: ["name"], value: "a"}]}

    assert check.(Broken.Selecting, fixture) ==
             [{:selection, {{"fixture 1", :content, :live}, {:blank_under, first}}}]

    nobody = [%{fields: ["name"], value: "z"}]
    assert check.(Broken.Selecting, Map.put(fixture, :selection, nobody)) == []

    # Unbound, the kit's selection is one no row holds.
    placeholder = {:selection, [%{fields: ["mwselected"], value: "mwselected"}]}
    assert Enum.uniq(whats(broken("blank_selected", :selection))) == [{:blank_under, placeholder}]

    assert Enum.uniq(whats(broken("unstable_selected", :selection))) ==
             [{:unstable_under, placeholder}]

    assert Enum.uniq(whats(broken("unstable_unselected", :selection))) ==
             [{:changed_under, {:selection, nil}}]

    for flaw <- ~w(blank_selected unstable_selected unstable_unselected),
        finding <- broken(flaw, :selection),
        do: assert(Conformance.format(finding) =~ ~r/\Aselection \(fixture 1, :\w+, live\): \S/)

    # One that ignores it, and a contained one, pass.
    assert broken("none", :selection) == []

    for {component, opts} <- @honest,
        do: assert(Conformance.check(:selection, component, opts) == [])

    # A fixture's selection the context refuses is a kit finding at its path.
    for bad <- [[], [%{fields: [], value: 1}], [%{fields: ["name"], value: nil}], "a"] do
      assert check.(Honest.Selecting, Map.put(fixture, :selection, bad)) ==
               [{:kit, {{"options", nil, nil}, {[:fixtures, 0, :selection], :not_a_selection}}}]
    end
  end

  @tag verifies: "kit-prepared"
  test "kit-prepared: prepare/2 answers data, purely and from stable fields, and render builds it itself given nil" do
    prepared = fn flaw ->
      Conformance.check(:prepared, Broken.Prepared,
        fixtures: [%{settings: %{"flaw" => flaw}}],
        now: @now
      )
    end

    # Honest, and without prepare/2, it passes; so does every honest component.
    assert prepared.("none") == []
    assert Conformance.check(Broken.Prepared, fixtures: [%{}], now: @now) == []

    for {component, opts} <- @honest,
        do: assert(Conformance.check(:prepared, component, opts) == [], inspect(component))

    where = {"fixture 1", nil, nil}

    assert prepared.("faults") ==
             [{:prepared, {where, {:bad_prepare, [{["flaw"], :unpreparable}]}}}]

    assert prepared.("malformed") ==
             [{:prepared, {where, {:bad_prepare, [{[], {:bad_prepare, :prepared}}]}}}]

    assert {:prepared, {where, :impure_prepare}} in prepared.("impure")
    assert prepared.("reads_size") == [{:prepared, {where, {:prepare_reads, :size}}}]
    assert prepared.("reads_now") == [{:prepared, {where, {:prepare_reads, :now}}}]

    assert prepared.("differs") ==
             [{:prepared, {{"fixture 1", :content, :live}, :prepared_differs}}]

    # The other checks render with the data a host would hand: a render that draws
    # nothing without it passes them.
    assert Conformance.check(:modes, Broken.Prepared,
             fixtures: [%{settings: %{"flaw" => "differs"}}],
             now: @now
           ) == []

    for flaw <- Broken.Prepared.flaws() -- ["none"],
        finding <- prepared.(flaw) do
      line = Conformance.format(finding)
      refute String.contains?(line, "\n")
      assert line =~ ~r/\Aprepared \(fixture 1(, :content, live)?\): prepare|renders/
    end

    assert Conformance.format({:prepared, {where, {:prepare_reads, :size}}}) ==
             "prepared (fixture 1): prepare/2 answers differently when the context's size changes, which doesn't hold for a placement's life"
  end

  @items Delivery.new!([%{title: "One"}, %{title: "Two"}, %{title: "Three"}])

  @tag verifies: "kit-held"
  test "kit-held: a render given held rows answers the bytes it draws given held: nil" do
    held = fn component, flaw ->
      Conformance.check(:held, component,
        fixtures: [%{settings: flaw, deliveries: %{"items" => @items}}],
        now: @now
      )
    end

    # A keyed render that takes its held rows passes every check; one that isn't keyed
    # passes, given entries it must ignore.
    assert held.(Honest.Keyed, %{}) == []
    opts = [fixtures: [%{deliveries: %{"items" => @items}}], now: @now]
    assert Conformance.check(Honest.Keyed, opts) == []
    assert held.(Broken.Held, %{"flaw" => "none"}) == []

    for {component, opts} <- @honest,
        do: assert(Conformance.check(:held, component, opts) == [], inspect(component))

    where = {"fixture 1", :content, :live}

    for flaw <- Broken.Held.flaws() -- ["none"] do
      assert held.(Broken.Held, %{"flaw" => flaw}) == [{:held, {where, :held_differs}}], flaw
    end

    assert Conformance.format({:held, {where, :held_differs}}) ==
             "held (fixture 1, :content, live): renders other bytes given held rows than given held: nil, which draws them"
  end

  @tag verifies: "kit-fixtures"
  test "every fixture runs and names its findings; defaults fill a bare one; unknown keys are refused" do
    findings =
      Conformance.check(:delivery, Broken,
        fixtures: [
          %{settings: %{"flaw" => "none"}},
          %{name: "styled", settings: %{"flaw" => "style_attribute"}}
        ],
        now: @now
      )

    assert findings != [] and Enum.all?(findings, &match?({:delivery, {{"styled", _, _}, _}}, &1))

    assert Conformance.check(:kinds, Honest.Menu, fixtures: [%{}], now: @now) == []

    kit = &{:kit, {{"options", nil, nil}, &1}}

    assert Conformance.check(:kinds, Honest.Menu, fixtures: [%{}, %{setting: %{}}, :nope]) ==
             [
               kit.({[:fixtures, 1, :setting], :unknown_key}),
               kit.({[:fixtures, 2], {:type, :map}})
             ]

    for bad <- [[], %{}, nil],
        do:
          assert(
            Conformance.check(:kinds, Honest.Menu, fixtures: bad) ==
              [kit.({[:fixtures], {:type, {:list, :map}}})]
          )
  end

  @tag verifies: "kind-rules"
  test "each kind's rules: a labeled nav of links, a real control, a container pattern, no menu role" do
    finds?("no_nav", :kinds, &(&1 == :no_nav))
    finds?("unnamed_nav", :kinds, &match?({:unnamed_nav, _}, &1))
    finds?("menu_role", :kinds, &match?({:menu_role, _}, &1))
    finds?("no_control", :kinds, &(&1 == :no_control))
    finds?("no_container", :kinds, &(&1 == :no_container_pattern))
    assert broken("none", :kinds) == []
    assert Conformance.check(:kinds, Honest.Tabs, now: @now) == []
    assert Conformance.check(:kinds, Honest.Field, now: @now) == []
  end

  @tag verifies: "rendering-rules-checked"
  test "the kit finds each rendering rule broken, and nothing in a render that keeps them all" do
    for {flaw, pattern} <- [
          {"style_attribute", &match?({:style_attribute, _}, &1)},
          {"style_element", &match?({:style_element, _}, &1)},
          {"inline_script", &match?({:inline_script, _}, &1)},
          {"onclick", &match?({:event_attribute, _, "onclick"}, &1)},
          {"javascript_url", &match?({:javascript_url, _, "href"}, &1)},
          {"foreign_img", &match?({:foreign_load, _, "src"}, &1)},
          {"foreign_srcset", &match?({:foreign_load, _, "srcset"}, &1)}
        ] do
      finds?(flaw, :delivery, pattern)
    end

    finds?("img_no_alt", :names, &match?({:unnamed, "img" <> _}, &1))
    finds?("unnamed_button", :names, &match?({:unnamed, "button" <> _}, &1))
    finds?("unnamed_svg", :names, &match?({:unnamed, "svg" <> _}, &1))
    finds?("bad_state", :names, &match?({:state, _, "aria-pressed", "yes"}, &1))
    finds?("dangling_reference", :names, &match?({:reference, _, "aria-controls", "nowhere"}, &1))
    finds?("literal_fill", :colors, &match?({:literal_color, _, "fill", "#ff0000"}, &1))
    finds?("bad_cue", :colors, &match?({:bad_cue, _, "hue"}, &1))

    # A link may go to another origin; a data: image is same-origin.
    assert Conformance.check(:delivery, Honest.Menu, now: @now) == []

    for check <- [:delivery, :names, :keyboard, :colors, :headings, :ids, :modes],
        do: assert(broken("none", check) == [], "#{check}")
  end

  @tag verifies: "kit-order"
  test "the order check passes role keys the slot's declarations pass and a fixture's bindings resolve" do
    check = fn answer, bindings ->
      fixture = %{settings: %{"answer" => answer}, bindings: bindings}
      Conformance.check(:order, Ordered, fixtures: [fixture], now: @now)
    end

    newest = [{{:role, "t"}, :desc}]
    resolved = %{"rows" => %{"t" => "at", "value" => "v", "other" => "w"}}

    # Resolved by a fixture's bindings, or not bound at all, which is not probed.
    assert check.(newest, resolved) == []
    assert check.(newest, %{}) == []
    assert check.([{{:role, "label"}, :asc}], resolved) == []

    assert Conformance.check(Ordered, fixtures: [%{settings: %{"answer" => newest}}], now: @now) ==
             []

    for bad <- [[{{:role, "nope"}, :asc}], [{{:role, "values"}, :asc}]] do
      assert whats(check.(bad, %{})) == [{:bad_order, "rows", bad}]
    end

    # A fixture's binding that lacks a required role in the order: its bindings aren't resolved.
    assert [{:order, {{"fixture 1", nil, nil}, {:unresolved_order, "rows", ^newest} = what}}] =
             check.(newest, %{"rows" => %{"value" => "v", "other" => "w"}})

    assert Conformance.format({:order, {{"fixture 1", nil, nil}, what}}) =~
             ~s(order for "rows" can't be resolved by the fixture's bindings)
  end

  @tag verifies: "kit-colors"
  test "a fixture's colors reach every context, renamed with the fields; bad ones are findings" do
    rows = [%{"k" => "ios"}, %{"k" => "web"}]

    fixture = %{
      deliveries: %{"items" => Delivery.new!(rows)},
      bindings: %{"items" => %{"key" => "k"}},
      colors: %{"k" => %{"ios" => {:color, "info"}}}
    }

    # Every check passes, the bindings check among them: it renames `k`, and its colors
    # follow it, so the renamed render colors `ios` as the given one does.
    assert Conformance.check(Honest.Colors, fixtures: [fixture], now: @now) == []

    render = Macaw.Component.Conformance.Render
    {[built], []} = render.fixtures([fixture])
    opts = [size: {640, 400}, theme: Macaw.Layers.Theme.default(), now: @now]
    assert render.context(opts, built).colors == fixture.colors

    {[bare], []} = render.fixtures([%{}])
    assert bare.colors == %{}

    kit = &{:kit, {{"options", nil, nil}, &1}}

    assert Conformance.check(:kinds, Honest.Colors,
             fixtures: [%{fixture | colors: %{"k" => %{"ios" => "#ff0000"}}}],
             now: @now
           ) == [kit.({[:fixtures, 0, :colors, "k", "ios"], :not_a_color})]
  end

  @tag verifies: "kit-schemas"
  test "a fixture's schemas reach the context; a bound delivery's schema must be given and match" do
    attrs = %{v: %{type: :number, unit: "ms"}, w: %{type: :number, unit: "s"}}
    schema = Macaw.Data.Schema.new!(attrs)
    rows = [%{v: 1, w: 2}, %{v: 3, w: 4}]
    delivery = Delivery.new!(rows, schema: Macaw.Data.Schema.version(schema))
    bindings = %{"points" => %{"values" => ["v", "w"]}}
    fixture = %{deliveries: %{"points" => delivery}, bindings: bindings}
    units = Macaw.Component.Test.Honest.Units

    # Given, as a struct or as attrs, every check sees the drawn table, units and all,
    # the bindings check renaming the schema's fields with the delivery's.
    for given <- [schema, attrs] do
      opts = [fixtures: [Map.put(fixture, :schemas, %{"points" => given})], now: @now]
      assert Conformance.check(units, opts) == []
    end

    # The component draws its table only with the schema; without, its invalid notice,
    # which is all the checks saw before fixtures carried schemas.
    draw = fn schemas ->
      {:ok, ctx} =
        Macaw.Component.Context.new(
          mode: :live,
          instance: "kit-a",
          size: {640, 400},
          heading_level: 2,
          theme: Macaw.Layers.Theme.default(),
          now: @now,
          bindings: bindings,
          schemas: schemas
        )

      units.render(:content, %{drawn: :live, context: ctx, deliveries: %{"points" => delivery}})
      |> Phoenix.HTML.safe_to_string()
    end

    assert draw.(%{"points" => schema}) =~ "v (ms)"
    refute draw.(%{}) =~ "<table>"

    # A delivery that names its schema with none given, or another, is a finding.
    assert Conformance.check(:bindings, units, fixtures: [fixture], now: @now) ==
             [{:bindings, {{"fixture 1", nil, nil}, {:no_schema, "points"}}}]

    other = Macaw.Data.Schema.new!(%{v: %{type: :number, unit: "ms"}, w: %{type: :number}})
    mismatched = Map.put(fixture, :schemas, %{"points" => other})

    assert [{:bindings, {_, {:schema_mismatch, "points", given, delivered}}} = finding] =
             Conformance.check(:bindings, units, fixtures: [mismatched], now: @now)

    assert given == Macaw.Data.Schema.version(other) and delivered == delivery.schema
    assert Conformance.format(finding) =~ "its delivery was produced under"

    # A delivery that names no schema is checked as it is.
    unnamed = %{fixture | deliveries: %{"points" => Delivery.new!(rows)}}
    assert Conformance.check(:bindings, units, fixtures: [unnamed], now: @now) == []

    # Schemas that don't build are the fixture's fault, by path, before anything renders.
    assert [{:kit, {{"options", nil, nil}, {[:fixtures, 0, :schemas, "points" | _], _}}} | _] =
             Conformance.check(:kinds, units,
               fixtures: [Map.put(fixture, :schemas, %{"points" => %{v: %{type: :nope}}})]
             )

    assert Conformance.check(:kinds, units, fixtures: [Map.put(fixture, :schemas, [])]) ==
             [{:kit, {{"options", nil, nil}, {[:fixtures, 0, :schemas], {:type, :map}}}}]
  end

  @tag verifies: "kit-schemas-version"
  test "kit-schemas-version: a component that checks its delivery's schema version passes the bindings check with the renamed schema's version" do
    schema = Macaw.Data.Schema.new!(%{v: %{type: :number}, w: %{type: :number}})
    rows = [%{v: 1, w: 2}, %{v: 3, w: 4}]
    versioned = Delivery.new!(rows, schema: Macaw.Data.Schema.version(schema))

    fixture = fn delivery ->
      %{
        deliveries: %{"points" => delivery},
        bindings: %{"points" => %{"values" => ["v", "w"]}},
        schemas: %{"points" => schema}
      }
    end

    # The given pair matches, and so does the renamed one: the delivery carries the renamed
    # schema's version, so the component draws its table both times.
    assert Conformance.check(Honest.Versioned, fixtures: [fixture.(versioned)], now: @now) == []

    # A delivery naming no version is renamed as it is.
    assert Conformance.check(:bindings, Honest.Versioned,
             fixtures: [fixture.(Delivery.new!(rows))],
             now: @now
           ) == []
  end

  @tag verifies: "kit-bindings"
  test "the bindings check passes a component that reads its fields from the context, and finds one that doesn't" do
    assert Conformance.check(Honest.Bound, @bound) == []

    placed = Delivery.table!(Delivery.new!([%{name: "a", v: 1, w: 2, at: {-73.5, 45.5}}]))
    assert Macaw.Data.Table.column_type(placed, :at) == :point

    # Rows keyed by string, tuple rows with names and types, and a column map rename too.
    for points <- [
          Delivery.new!([%{"name" => "a", "v" => 1, "w" => 2}]),
          Delivery.new!([{"a", 1, 2}, {"b", 3, 4}], names: [:name, :v, :w], types: %{v: :number}),
          Delivery.new!(%{name: ["a", "b"], v: [1, 2], w: [3, 4]}),
          # A table's rows are read as row maps.
          Delivery.new!(Delivery.table!(@points)),
          # A table with a column of number pairs, packed as `:point` since macaw_data 0.18.
          Delivery.new!(placed),
          # Honest.Bound draws `served.stale`, so a rename that lost it would change the render.
          Delivery.new!([%{name: "a", v: 1, w: 2}], served: [stale: true])
        ] do
      opts = put_in(@bound, [:fixtures, Access.at(0), :deliveries, "points"], points)
      assert Conformance.check(:bindings, Honest.Bound, opts) == [], inspect(points)

      assert Conformance.check(:bindings, Broken.Bound, opts) ==
               [bindings: {{"fixture 1", :content, :live}, {:ignores_binding, "points"}}]
    end

    # A hand-built delivery that can't be rebuilt with its fields renamed is a finding of its
    # own, its faults Delivery.new/2's, never a raise.
    bad = %{Delivery.new!([%{"name" => "a", "v" => 1, "w" => 2}]) | schema: 7}
    opts = put_in(@bound, [:fixtures, Access.at(0), :deliveries, "points"], bad)

    assert [bindings: {{"fixture 1", nil, nil}, {:unrenamable, "points", [_ | _]} = what}] =
             Conformance.check(:bindings, Honest.Bound, opts)

    assert Conformance.format({:bindings, {{"fixture 1", nil, nil}, what}}) =~
             ~s(can't be rebuilt with its fields renamed)

    # A hand-built delivery whose rows Table.rows/1 refuses is the same finding, its faults the
    # delivery's: macaw_data 0.12's rows/1 answers them as a value.
    refused = %{Delivery.new!([%{"name" => "a", "v" => 1, "w" => 2}]) | rows: %URI{}}
    opts = put_in(@bound, [:fixtures, Access.at(0), :deliveries, "points"], refused)

    assert Conformance.check(:bindings, Honest.Bound, opts) ==
             [
               bindings:
                 {{"fixture 1", nil, nil},
                  {:unrenamable, "points", [{[:rows], {:type, :source}}]}}
             ]

    [finding] = Conformance.check(:bindings, Broken.Bound, @bound)
    assert finding == {:bindings, {{"fixture 1", :content, :live}, {:ignores_binding, "points"}}}

    assert Conformance.format(finding) ==
             ~s{bindings (fixture 1, :content, live): does not read the fields bound in "points" from the context's bindings}

    # A fixture without bindings is not probed; every check renders with a fixture's bindings.
    unbound = [fixtures: [%{deliveries: %{"points" => @points}}], now: @now]
    assert Conformance.check(:bindings, Broken.Bound, unbound) == []
    assert Conformance.check(Honest.Bound, @bound) == []

    # A contained component's value is rebuilt from the renamed deliveries.
    scene = [
      fixtures: [%{deliveries: %{"frames" => @points}, bindings: %{"frames" => %{"n" => "v"}}}],
      now: @now
    ]

    assert Conformance.check(:bindings, Honest.Scene, scene) == []

    # Bindings the context refuses are the fixture's fault, named before anything renders.
    assert [{:kit, {{"options", nil, nil}, {[:fixtures, 0, :bindings | _], _}}} | _] =
             Conformance.check(:bindings, Honest.Bound,
               fixtures: [%{bindings: %{"points" => %{"label" => ""}}}],
               now: @now
             )
  end

  @tag verifies: "kit-bindings-order"
  test "kit-bindings-order: a component that orders twelve bound fields by name passes the bindings check; one that ignores a binding still fails" do
    values = for c <- ?a..?l, do: <<c>>
    row = fn i -> Map.new([{"name", "p#{i}"} | Enum.map(values, &{&1, i})]) end
    points = Delivery.new!([row.(1), row.(2)])

    opts = fn points, values ->
      [
        fixtures: [
          %{
            deliveries: %{"points" => points},
            bindings: %{"points" => %{"label" => "name", "values" => values}}
          }
        ],
        now: @now
      ]
    end

    # Twelve value fields and a label: past ten, the tokens still sort as the fields do, so
    # the caption, which lists the fields by name in one text node, reads the same.
    assert Conformance.check(:bindings, Honest.Sorted, opts.(points, values)) == []

    # Fields ordered with case folded don't sort as their tokens do; each element's
    # children are compared as a multiset, so the columns read the same too.
    folded = ["B", "a", "C"]
    mixed = Delivery.new!([%{"name" => "p", "B" => 1, "a" => 2, "C" => 3}])
    assert Conformance.check(:bindings, Honest.Sorted, opts.(mixed, folded)) == []

    # One that reads its label field by name, whatever the binding says, is still found.
    for {points, values} <- [{points, values}, {mixed, folded}] do
      assert Conformance.check(:bindings, Broken.Sorted, opts.(points, values)) ==
               [bindings: {{"fixture 1", :content, :live}, {:ignores_binding, "points"}}]
    end
  end
end
