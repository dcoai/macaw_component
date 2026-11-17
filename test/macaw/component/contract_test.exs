defmodule Macaw.Component.ContractTest do
  # The behavior, its static declarations and the dispatch functions (spec/01 §1, §1.1,
  # §1.4, §1.8, §2).
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Component.Test.{Answers, BadParameters, Cards, Dense, Documents, Fixed, Ordered}
  alias Macaw.Component.Context
  alias Macaw.Component.Test.Honest.Design
  alias Macaw.Component.Slot
  alias Macaw.Data.Schema
  alias Macaw.Data.Source.Order

  doctest Macaw.Component

  # A context at a size and a pixel ratio, as a host hands budget/4 and reducer/4.
  defp at(size, ratio \\ 1) do
    {:ok, context} =
      Context.new(
        mode: :live,
        instance: "c1",
        size: size,
        ratio: ratio,
        now: ~U[2026-11-16 12:00:00Z]
      )

    context
  end

  defp compile(source), do: Code.compile_string(source, "nofile")

  defp component(opts, body \\ ~s|def render(_kind, _assigns), do: {:safe, ""}|) do
    mod = "Macaw.Component.Test.Gen#{System.unique_integer([:positive])}"
    compile("defmodule #{mod} do\n use Macaw.Component, #{opts}\n #{body}\nend")
  end

  @tag verifies: "behavior-use"
  test "use defines __component__/0 from its options and the optional callbacks default" do
    assert Cards.__component__() == %{
             name: "test.cards",
             kinds: [:navigation, :content],
             hooks: %{"Cards" => "test/support/hooks/cards.js"},
             assets: ["priv/static/cards.css"],
             inline: false
           }

    assert Fixed.__component__() == %{
             name: "test.fixed",
             kinds: [:content],
             hooks: %{},
             assets: [],
             inline: false
           }

    assert Fixed.parameters() == %{}
    assert Fixed.declarations(%{}) == {:ok, []}
    refute function_exported?(Fixed, :budget, 3)
    refute function_exported?(Fixed, :init, 2)
  end

  @tag verifies: "behavior-inline"
  test "behavior-inline: use takes inline:, false by default, and info/1 answers it; one that is no boolean is refused" do
    assert {:ok, %{inline: false}} = Component.info(Fixed)

    [{inline, _}] = component(~s|name: "a.inline", kinds: [:content], inline: true|)
    assert inline.__component__().inline == true
    assert {:ok, %{inline: true}} = Component.info(inline)

    [{block, _}] = component(~s|name: "a.block", kinds: [:content], inline: false|)
    assert {:ok, %{inline: false}} = Component.info(block)

    for bad <- [~s|"yes"|, "1", "nil"] do
      assert_raise ArgumentError, ~r/inline: is true or false, got #{Regex.escape(bad)}/, fn ->
        component(~s|name: "a", kinds: [:content], inline: #{bad}|)
      end
    end
  end

  @tag verifies: "behavior-use"
  test "use refuses a bad option at compile time, naming it" do
    for {opts, message} <- [
          {~s|kinds: [:content]|, ~r/needs name:/},
          {~s|name: "a"|, ~r/needs kinds:/},
          {~s|name: "a", kinds: [:content], tint: 1|, ~r/unknown option :tint/},
          {~s|name: "My.Cards", kinds: [:content]|, ~r/lower-case words joined by dots/},
          {~s|name: "a.", kinds: [:content]|, ~r/lower-case words joined by dots/},
          {~s|name: "a", kinds: []|, ~r/non-empty list/},
          {~s|name: "a", kinds: [:widget]|, ~r/:widget is not a kind/},
          {~s|name: "a", kinds: [:content, :content]|, ~r/lists a kind twice/}
        ] do
      assert_raise ArgumentError, message, fn -> component(opts) end
    end

    assert [{_mod, _}] = component(~s|name: "pkg.sub.cards_2", kinds: [:content]|)
  end

  @tag verifies: "kinds-clauses"
  test "every declared kind needs a render clause, and a clause for an undeclared kind fails" do
    assert Component.kinds() == [:navigation, :content, :control, :container]

    assert_raise CompileError, ~r/declares the kind :control but render\/2 has no clause/, fn ->
      component(~s|name: "a", kinds: [:content, :control]|, ~s|def render(:content, _a), do: ""|)
    end

    assert_raise CompileError, ~r/clause for :control, which .* doesn't declare/, fn ->
      component(
        ~s|name: "a", kinds: [:content]|,
        ~s|def render(:content, _a), do: ""\n def render(:control, _a), do: ""|
      )
    end

    assert_raise CompileError, ~r/defines no render\/2/, fn ->
      component(~s|name: "a", kinds: [:content]|, "")
    end

    # A catch-all clause covers every kind.
    assert [{_mod, _}] =
             component(~s|name: "a", kinds: [:content, :control]|, ~s|def render(_k, _a), do: ""|)
  end

  @tag verifies: "assets-static"
  test "hooks and assets are checked at compile time" do
    for {opts, message} <- [
          {~s|hooks: %{"cards" => "priv/static/c.js"}|, ~r/capitalized word/},
          {~s|hooks: %{"Cards" => "/priv/static/c.js"}|, ~r/relative path/},
          {~s|hooks: %{"Cards" => "priv/../c.js"}|, ~r/without \.\./},
          {~s|hooks: %{"Cards" => "priv/static/c.ts"}|, ~r/\.js/},
          {~s|hooks: ["Cards"]|, ~r/hooks: is a map/},
          {~s|assets: ["priv/static/c.exe"]|, ~r/\.css, \.svg/},
          {~s|assets: "priv/static/c.css"|, ~r/assets: is a list/}
        ] do
      assert_raise ArgumentError, message, fn ->
        component(~s|name: "a", kinds: [:content], | <> opts)
      end
    end

    assert [{_m, _}] =
             component(
               ~s|name: "a", kinds: [:content], hooks: %{"Map2" => "test/support/hooks/map.js"}, | <>
                 ~s|assets: ["priv/static/a.css", "priv/fonts/a.woff2"]|
             )
  end

  @tag verifies: "assets-hook-export"
  test "assets-hook-export: each hook file's default export is the hook object, at compile time" do
    for {file, message} <- [
          {"test/support/hooks/function.js",
           ~r/Cards's file .*function\.js doesn't export the hook object/},
          {"test/support/hooks/named.js",
           ~r/Cards's file .*named\.js doesn't export the hook object/},
          {"test/support/hooks/missing.js", ~r/Cards's file .*missing\.js can't be read/}
        ] do
      assert_raise ArgumentError, message, fn ->
        component(~s|name: "a", kinds: [:content], hooks: %{"Cards" => "#{file}"}|)
      end
    end

    # An identifier, an object literal, or `export { Name as default }`.
    hooks =
      ~s|%{"Cards" => "test/support/hooks/cards.js", "Other" => "test/support/hooks/other.js", | <>
        ~s|"Map2" => "test/support/hooks/map.js"}|

    assert [{_m, _}] = component(~s|name: "a", kinds: [:content], hooks: | <> hooks)
  end

  @tag verifies: "behavior-dispatch"
  test "component?/1 and info/1 tell a component from another module" do
    assert Component.component?(Cards)
    refute Component.component?(String)
    refute Component.component?(NoSuchModule)
    assert {:ok, %{name: "test.cards"}} = Component.info(Cards)
    assert Component.info(String) == :error
  end

  @tag verifies: "behavior-dispatch"
  test "parameters/1 checks every parameter by name; settings/2 validates and fills defaults" do
    assert {:ok, %{"columns" => _}} = Component.parameters(Cards)

    assert {:error, faults} = Component.parameters(BadParameters)
    assert {[""], :bad_name} in faults
    assert {["open"], :bindable_without_default} in faults
    assert Enum.any?(faults, &match?({["kind", :type], _}, &1))
    assert faults == Enum.sort_by(faults, &elem(&1, 0))

    assert Component.settings(Cards, %{"columns" => 2}) ==
             {:ok, %{"columns" => 2, "label" => "Cards", "bins" => 10}}

    assert {:error, [{["columns"], {:enum, _}}, {["zoom"], :unknown_param}]} =
             Component.settings(Cards, %{"columns" => 9, "zoom" => 1})
  end

  @tag verifies: "budget-answers"
  test "budget/4 reaches budget/3, answers nil without it, and refuses a bad answer" do
    settings = %{"columns" => 2, "label" => "x", "bins" => 10}
    assert Component.budget(Cards, "items", settings, at({400, 300})) == {:ok, 20}
    assert Component.budget(Cards, "other", settings, at({400, 300})) == {:ok, nil}
    assert Component.budget(Fixed, "items", %{}, at({400, 300})) == {:ok, nil}

    for bad <- [0, -1, 2.5, "10", :all] do
      assert Component.budget(Answers, "s", %{"answer" => bad}, at({1, 1})) ==
               {:error, {:bad_budget, bad}}
    end
  end

  @tag verifies: "budget-ratio"
  test "budget-ratio: budget/4 and reducer/4 hand a context-taking arity the context, so a budget counting device pixels asks twice the points at ratio 2; size-only arities answer the same at every ratio" do
    assert Component.budget(Dense, "points", %{}, at({400, 300})) == {:ok, 400}
    assert Component.budget(Dense, "points", %{}, at({400, 300}, 2)) == {:ok, 800}
    assert Component.budget(Dense, "points", %{}, at({400.5, 300}, 1.5)) == {:ok, 601}
    assert Component.budget(Dense, "other", %{}, at({400, 300}, 2)) == {:ok, nil}
    assert Component.reducer(Dense, "points", %{}, at({400, 300})) == {:ok, {"m4", 400}}
    assert Component.reducer(Dense, "points", %{}, at({400, 300}, 2)) == {:ok, {"m4", 800}}

    # Both arities: the context-taking one answers, and at ratio 1 as the size-only one.
    line = %{"design" => %{"mark" => "line", "vars" => %{}}}
    assert Component.reducer(Design, "rows", line, at({500, 200})) == {:ok, {"m4", 500}}
    assert Component.reducer(Design, "rows", line, at({500, 200}, 2)) == {:ok, {"m4", 1000}}
    assert Component.budget(Design, "rows", line, at({500, 200}, 2)) == {:ok, 1000}
    sum = %{"design" => %{"mark" => "sum", "vars" => %{}}}
    assert Component.reducer(Design, "rows", sum, at({500, 200}, 2)) == {:ok, :none}

    # Size-only arities are read at ratio 1, whatever the context's ratio.
    settings = %{"columns" => 2, "label" => "x", "bins" => 10}

    for ratio <- [1, 2, 3.5] do
      assert Component.budget(Cards, "items", settings, at({400, 300}, ratio)) == {:ok, 20}
      assert Component.budget(Fixed, "items", %{}, at({400, 300}, ratio)) == {:ok, nil}
      assert Component.reducer(Cards, "items", %{}, at({400, 300}, ratio)) == {:ok, nil}
    end

    # A context-taking arity's bad answer is refused as a size-only one's.
    assert Component.budget(
             Macaw.Component.Test.Broken,
             "rows",
             %{"flaw" => "bad_budget"},
             at({1, 1}, 2)
           ) ==
             {:error, {:bad_budget, 0}}
  end

  @tag verifies: "reducer-answers"
  test "reducer-answers: reducer/4 reaches reducer/3 for a slot and size, nil without it, and refuses a bad answer" do
    line = %{"design" => %{"mark" => "line", "vars" => %{}}}
    assert Component.reducer(Design, "rows", line, at({500, 200})) == {:ok, {"m4", 500}}
    assert Component.reducer(Design, "rows", line, at({640.4, 200})) == {:ok, {"m4", 641}}
    sum = %{"design" => %{"mark" => "sum", "vars" => %{}}}
    assert Component.reducer(Design, "rows", sum, at({500, 200})) == {:ok, :none}
    bar = %{"design" => %{"mark" => "bar", "vars" => %{}}}
    assert Component.reducer(Design, "rows", bar, at({500, 200})) == {:ok, nil}
    assert Component.reducer(Cards, "items", %{}, at({400, 300})) == {:ok, nil}

    for good <- [{"lttb", 3}, {"m4", 1}, :none, nil] do
      assert Component.reducer(Answers, "s", %{"answer" => good}, at({1, 1})) == {:ok, good}
    end

    for bad <- [{"", 3}, {"m4", 0}, {"m4", 2.5}, {:m4, 3}, {"m4", 3, 1}, "m4", :all, [{"m4", 3}]] do
      assert Component.reducer(Answers, "s", %{"answer" => bad}, at({1, 1})) ==
               {:error, {:bad_reducer, bad}}
    end
  end

  @tag verifies: "parameters-qualified"
  test "parameters-qualified: variables/2 answers a document's variables as qualified parameters, and settings/2 checks their literals" do
    vars = %{
      "threshold" => %{type: :number, default: 90},
      "unit" => %{type: :category, values: ["ms", "s"], default: "ms"},
      "note" => %{type: :term, default: nil},
      "floor" => %{type: :number}
    }

    settings = %{"design" => %{"mark" => "line", "vars" => vars}}

    assert Component.variables(Design, settings) ==
             {:ok,
              %{
                "vars.threshold" => %{type: :number, default: 90, bindable: true},
                "vars.unit" => %{
                  type: :category,
                  values: ["ms", "s"],
                  default: "ms",
                  bindable: true
                },
                "vars.note" => %{type: :term, default: nil, bindable: false},
                "vars.floor" => %{type: :number, bindable: false}
              }}

    # None without variables/1; settings/2 then refuses a qualified name as unknown.
    assert Component.variables(Cards, %{}) == {:ok, %{}}

    assert {:error, [{["vars.x"], :unknown_param}, {["zoom"], :unknown_param}]} =
             Component.settings(Cards, %{"vars.x" => 1, "zoom" => 2})

    # A literal is checked by its type and values, kept, and never filled in.
    assert {:ok, checked} = Component.settings(Design, Map.put(settings, "vars.threshold", 75))
    assert checked["vars.threshold"] == 75
    refute Map.has_key?(checked, "vars.unit")

    assert Component.settings(
             Design,
             Map.merge(settings, %{
               "vars.threshold" => "high",
               "vars.unit" => "h",
               "vars.gone" => 1
             })
           ) ==
             {:error,
              [
                {["vars.gone"], :unknown_param},
                {["vars.threshold"], {:type, :number}},
                {["vars.unit"], {:enum, ["ms", "s"]}}
              ]}

    # Declarations never see a qualified parameter, and variables/1 sees bindables at
    # their defaults.
    assert Component.declarations(Design, Map.put(settings, "vars.threshold", 75)) ==
             Component.declarations(Design, settings)

    # The component's faults pass through; an answer's faults are each at its name.
    assert Component.variables(Design, %{"design" => %{"vars" => 1}}) ==
             {:error, [{["design", "vars"], {:type, :map}}]}

    asked = fn answer -> Component.variables(Documents, %{"answer" => answer}) end

    assert asked.(
             {:ok, %{"x" => %{type: :number}, ".y" => %{type: :number}, "a." => %{type: :text}}}
           ) ==
             {:error,
              [{[".y"], :not_qualified}, {["a."], :not_qualified}, {["x"], :not_qualified}]}

    assert asked.({:ok, %{"answer.x" => %{type: :nope}}}) ==
             {:error,
              [
                {["answer.x", :type],
                 {:enum, [:time, :number, :category, :text, :color, :point, :term]}}
              ]}

    assert asked.(:nope) == {:error, [{[], {:bad_variables, :nope}}]}
    assert asked.({:ok, [1]}) == {:error, [{[], {:bad_variables, {:ok, [1]}}}]}

    assert Component.variables(Answers, %{"answer" => {:ok, %{}}}) ==
             {:error, [{[], :no_document}]}
  end

  @tag verifies: "parameters-bind"
  test "parameters-bind: bind/3 checks each binding to a declared state source, every fault at once" do
    vars = %{
      "threshold" => %{type: :number, default: 90},
      "unit" => %{type: :category, values: ["ms", "s"], default: "ms"},
      "note" => %{type: :term, default: nil},
      "floor" => %{type: :number}
    }

    design = %{"mark" => "line", "vars" => vars}

    states = %{
      "limit" => %{type: :number},
      "label" => %{type: :text},
      "units" => %{type: :category, values: ["ms"]},
      "scale" => %{type: :category, values: ["ms", "h"]},
      "any" => %{type: :category}
    }

    assert Component.bind(
             Design,
             %{
               "design" => design,
               "title" => {:state, "label"},
               "vars.threshold" => {:state, "limit"},
               "vars.unit" => {:state, "units"}
             },
             states
           ) ==
             {:ok, %{"title" => "label", "vars.threshold" => "limit", "vars.unit" => "units"}}

    assert Component.bind(
             Design,
             %{
               "design" => design,
               "vars.threshold" => {:state, "label"},
               "vars.note" => {:state, "label"},
               "vars.floor" => {:state, "limit"},
               "vars.unit" => {:state, "scale"},
               "vars.gone" => {:state, "limit"},
               "title" => {:state, "nowhere"}
             },
             Map.put(states, "label", %{type: :text})
           ) ==
             {:error,
              [
                {["title"], {:unknown_state, "nowhere"}},
                {["vars.floor"], :bindable_without_default},
                {["vars.gone"], :unknown_param},
                {["vars.note"], {:not_bindable, "vars.note"}},
                {["vars.note"], {:state_type, "label", :text, :term}},
                {["vars.threshold"], {:state_type, "label", :text, :number}},
                {["vars.unit"], {:state_values, "scale"}}
              ]}

    # A parameter not bindable; bound, its variables are the default document's.
    assert Component.bind(Design, %{"design" => {:state, "label"}}, states) ==
             {:error,
              [
                {["design"], {:not_bindable, "design"}},
                {["design"], {:state_type, "label", :text, {:document, :design}}}
              ]}

    # A state with no values under a parameter with values.
    assert Component.bind(Design, %{"design" => design, "vars.unit" => {:state, "any"}}, states) ==
             {:error, [{["vars.unit"], {:state_values, "any"}}]}

    # Literal faults first: the variables follow from them.
    assert Component.bind(Design, %{"title" => 1, "vars.threshold" => {:state, "limit"}}, states) ==
             {:error, [{["title"], {:type, :text}}]}
  end

  @tag verifies: "order-answers"
  test "order/3 reaches order/2, answers [] without it, and refuses an answer of no order's shape" do
    good = [{"p50", :desc}, {:host, :asc}]
    assert Component.order(Answers, "s", %{"answer" => good}) == {:ok, good}
    assert Component.order(Answers, "s", %{"answer" => []}) == {:ok, []}
    assert Component.order(Fixed, "items", %{}) == {:ok, []}

    for bad <- [
          nil,
          :asc,
          [{"p50", :down}],
          [{"p50", :asc}, {:p50, :desc}],
          [{1, :asc}],
          ["p50"],
          [{"p50", :asc} | :tail]
        ] do
      assert Component.order(Answers, "s", %{"answer" => bad}) == {:error, {:bad_order, bad}}
    end
  end

  @tag verifies: "order-roles"
  test "order/3 answers role keys the slot's declarations pass, and refuses the rest" do
    for good <- [
          [{{:role, "t"}, :desc}],
          [{{:role, "t"}, :desc}, {"p50", :asc}],
          [{:p50, :asc}, {{:role, "value"}, :asc}, {{:role, "label"}, :desc}],
          [{{:role, "other"}, :asc}]
        ] do
      assert Component.order(Ordered, "rows", %{"answer" => good}) == {:ok, good}
    end

    for bad <- [
          # Undeclared, and named twice.
          [{{:role, "nope"}, :asc}],
          [{{:role, "t"}, :asc}, {{:role, "t"}, :desc}],
          # No one field to sort by, and a type with no order.
          [{{:role, "values"}, :asc}],
          [{{:role, "at"}, :asc}],
          [{{:role, "mixed"}, :asc}],
          # A role key of no shape, and a bad field key beside a good role key.
          [{{:role, "t"}, :down}],
          [{{:role, :t}, :asc}],
          [{{:role, "t"}, :asc}, {"p50", :down}],
          [{"p50", :asc}, {:p50, :desc}, {{:role, "t"}, :asc}]
        ] do
      assert Component.order(Ordered, "rows", %{"answer" => bad}) == {:error, {:bad_order, bad}},
             inspect(bad)
    end

    # A slot the component doesn't declare has no roles.
    role = [{{:role, "t"}, :asc}]
    assert Component.order(Ordered, "nope", %{"answer" => role}) == {:error, {:bad_order, role}}

    # Settings that build no declarations can't pass a role key. A field-keyed order never
    # asks: this component's declarations fail for every answer that is an order.
    assert Component.order(Answers, "s", %{"answer" => role}) == {:error, {:bad_order, role}}
    assert Component.order(Answers, "s", %{"answer" => [{"p50", :asc}]}) == {:ok, [{"p50", :asc}]}
  end

  @tag verifies: "order-resolve"
  test "resolve_order/4 answers an order in fields, for the slot's resolved bindings" do
    resolve = fn answer, bindings ->
      Component.resolve_order(Ordered, "rows", %{"answer" => answer}, bindings)
    end

    bound = %{"t" => "at", "value" => "v", "other" => "w", "values" => ["v", "w"]}

    # In place, beside a field key kept as given.
    assert resolve.([{{:role, "t"}, :desc}], bound) == {:ok, [{"at", :desc}]}

    assert resolve.([{:host, :asc}, {{:role, "value"}, :desc}, {"p50", :asc}], bound) ==
             {:ok, [{:host, :asc}, {"v", :desc}, {"p50", :asc}]}

    # An unbound window role reads the window field through Slot.resolve/3, optional or not.
    {:ok, %{slots: %{"rows" => slot}}} = Component.declarations(Ordered, %{})

    schema =
      Schema.new!(%{
        stamp: %{type: :time, window: true},
        v: %{type: :number},
        w: %{type: :number},
        name: %{type: :text}
      })

    {:ok, resolved} = Slot.resolve(slot, schema, %{"value" => "v", "other" => "w"})

    assert resolve.([{{:role, "t"}, :desc}], resolved) == {:ok, [{"stamp", :desc}]}
    assert resolve.([{{:role, "when"}, :desc}], resolved) == {:ok, [{"stamp", :desc}]}

    # An unbound optional role drops its key, and an optional role bound takes its place.
    assert resolve.([{{:role, "label"}, :asc}, {{:role, "t"}, :desc}], resolved) ==
             {:ok, [{"stamp", :desc}]}

    assert resolve.([{{:role, "label"}, :asc}], Map.put(resolved, "label", "name")) ==
             {:ok, [{"name", :asc}]}

    # Bindings that are no resolved binding are refused, never an order of fewer keys.
    for {answer, bindings} <- [
          {[{{:role, "value"}, :asc}], %{}},
          {[{{:role, "t"}, :asc}], %{"value" => "v"}},
          {[{{:role, "value"}, :asc}], %{"value" => ["v"]}},
          {[{{:role, "value"}, :asc}], %{"value" => :v}},
          {[{{:role, "value"}, :asc}], %{"value" => ""}}
        ] do
      assert resolve.(answer, bindings) == {:error, {:bad_order, answer}}, inspect(bindings)
    end

    # Two roles on one field, which Slot.check/3 passes: the later key can't decide anything.
    same = %{"t" => "at", "value" => "v", "other" => "v"}
    assert Slot.check(slot, schema, %{"value" => "v", "other" => "v"}) == :ok

    assert resolve.([{{:role, "value"}, :asc}, {{:role, "other"}, :desc}], same) ==
             {:ok, [{"v", :asc}]}

    # And a role's field beside a field key, by either spelling, whichever comes first.
    assert resolve.([{:v, :desc}, {{:role, "value"}, :asc}], same) == {:ok, [{:v, :desc}]}
    assert resolve.([{{:role, "value"}, :asc}, {:v, :desc}], same) == {:ok, [{"v", :asc}]}

    # A field-keyed order is order/3's answer, whatever the bindings hold.
    fields = [{"p50", :desc}, {:host, :asc}]
    assert resolve.(fields, %{}) == {:ok, fields}
    assert Component.resolve_order(Fixed, "items", %{}, %{}) == {:ok, []}

    assert Component.resolve_order(Answers, "s", %{"answer" => fields}, %{"t" => "at"}) ==
             {:ok, fields}

    # order/3's refusals pass through.
    for bad <- [[{{:role, "nope"}, :asc}], [{{:role, "values"}, :asc}], [{"p50", :down}], nil] do
      assert resolve.(bad, bound) == {:error, {:bad_order, bad}}
    end

    # What it answers is a request's order, against the schema a binding passed for.
    {:ok, order} =
      resolve.(
        [{{:role, "t"}, :desc}, {{:role, "value"}, :asc}, {{:role, "other"}, :asc}],
        resolved
      )

    assert order == [{"stamp", :desc}, {"v", :asc}, {"w", :asc}]
    assert Order.shape(order) == []
    assert Order.faults(order, schema) == []
  end

  @tag verifies: "behavior-declarations"
  test "declarations/2 validates settings first, builds the answer, and refuses a bad shape" do
    assert {:ok, %Component.Declarations{events: ["open"], reading: :scan}} =
             Component.declarations(Cards, %{})

    assert {:error, [{["columns"], {:enum, _}}]} =
             Component.declarations(Cards, %{"columns" => 7})

    for bad <- [:ok, {:ok, "x"}, nil, {:error, []}] do
      assert Component.declarations(Answers, %{"answer" => bad}) ==
               {:error, [{[], {:bad_declarations, bad}}]}
    end

    assert Component.declarations(Answers, %{"answer" => {:error, [{[:x], :mine}]}}) ==
             {:error, [{[:x], :mine}]}

    assert {:error, [{[:reading], _}]} =
             Component.declarations(Answers, %{"answer" => {:ok, [reading: :skim]}})
  end

  @tag verifies: "behavior-declarations"
  test "faults format as lines a person reads" do
    assert Component.format_fault({[:slots, "items", :requires], :unknown_key}) ==
             "slots.items.requires: is not a key here"

    assert Component.format_fault({[], {:bad_declarations, :ok}}) == "declarations/1 answered :ok"

    assert Component.format_fault({[:events], {:duplicate, "open"}}) ==
             ~s|events: "open" is declared twice|

    assert is_binary(Component.format_fault({[:x, 1], {:anything, :else}}))
  end

  @tag verifies: "parameters-static"
  test "declarations/1 sees every bindable parameter at its default whatever the settings give" do
    # Cards answers access: "leaked" if it ever sees bins other than its default.
    assert {:ok, %{access: nil}} = Component.declarations(Cards, %{"bins" => 99})
    assert {:ok, %{access: nil}} = Component.declarations(Cards, %{})
  end
end
