if Code.ensure_loaded?(LazyHTML) do
  defmodule Macaw.Component.Conformance do
    @moduledoc """
    The component conformance kit (spec/04): the contract and the rendering rules as
    checks, so a component author proves conformance by running it.

        defmodule MyApp.CardsConformanceTest do
          use ExUnit.Case, async: true

          use Macaw.Component.Conformance,
            component: MyApp.Cards,
            fixtures: [%{settings: %{"columns" => 2}, deliveries: %{"items" => delivery}}]
        end

    **Two layers.** `check(check, component, opts)` answers one check's findings,
    `{check, {where, what}}` terms, `[]` for a component that passes; `check(component,
    opts)` runs every check, then each check set's; `format/1` words a finding. `use`
    writes one test per check. The kit references no ExUnit function itself, so it loads
    in production; it is compiled only when `lazy_html` is present.

    A check runs the component's callbacks in the caller's process: a raise is the test's
    failure, with its stacktrace.

    **The kit's misuse is a finding, never a raise** (#12, #32): an unknown option, check
    set or check, a module that isn't a component, and fixtures that aren't a non-empty
    list of maps of fixture keys, or whose bindings the context refuses, are
    `{:kit, {{"options", nil, nil}, fault}}`, a fault by option path, every one, judged
    before anything renders. `use` refuses a missing `component:` or an unknown option
    while the test compiles.
    """

    alias Macaw.Component.Conformance.{Checks, Render, Visual}

    @checks [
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

    # Check sets by name, in order: `{set, checks}`.
    @sets [visual: Macaw.Component.Conformance.Visual.checks()]
    @options [:fixtures, :check_sets, :theme, :size, :now]

    @typedoc "A finding: the check, then where (the fixture, kind and mode) and what failed."
    @type finding :: {atom(), {{String.t(), atom() | nil, atom() | nil}, term()}}

    @doc """
    The checks of spec/04 §2, in order. The list is the count: a check added here is a
    row added to the spec's table and a line added below (#13).

        iex> Macaw.Component.Conformance.checks()
        [:declarations, :kinds, :modes, :delivery, :headings, :names, :keyboard, :colors, :ids,
         :drawn, :budget, :order, :contained, :bindings, :context, :selection, :prepared, :held]
    """
    @spec checks() :: [atom(), ...]
    def checks, do: @checks

    @doc "The check sets, in order."
    @spec check_sets() :: [atom()]
    def check_sets, do: Enum.map(@sets, &elem(&1, 0))

    @doc """
    A check set's checks, in order: `{:ok, checks}`, or `{:enum, sets}` for a name that is
    no check set.

        iex> Macaw.Component.Conformance.checks(:audio)
        {:error, [{[], {:enum, [:visual]}}]}
    """
    @spec checks(atom()) :: {:ok, [atom(), ...]} | {:error, [Macaw.Base.Fault.t(), ...]}
    def checks(set) do
      case List.keyfind(@sets, set, 0) do
        {^set, checks} -> {:ok, checks}
        nil -> {:error, [{[], {:enum, check_sets()}}]}
      end
    end

    @doc "Every check, then each check set's in `check_sets:`, over a component."
    @spec check(module(), keyword()) :: [finding()]
    def check(component, opts) when is_atom(component) and is_list(opts) do
      with {:ok, opts} <- options(opts, component, []) do
        sets = Enum.flat_map(Keyword.fetch!(opts, :check_sets), &(&1 |> checks() |> elem(1)))
        Enum.flat_map(@checks ++ sets, &run(&1, component, opts))
      end
    end

    @doc "One check's findings over a component."
    @spec check(atom(), module(), keyword()) :: [finding()]
    def check(check, component, opts) when is_atom(check) and is_list(opts) do
      known? = check in @checks or Enum.any?(@sets, fn {_set, checks} -> check in checks end)
      unknown = if known?, do: [], else: [{[:check], {:enum, all_checks()}}]

      with {:ok, opts} <- options(opts, component, unknown), do: run(check, component, opts)
    end

    defp all_checks, do: @checks ++ Enum.flat_map(@sets, &elem(&1, 1))

    defp run(check, component, opts) do
      if check in Visual.checks(),
        do: check |> Visual.run(component, opts) |> Enum.uniq() |> Enum.map(&{check, &1}),
        else: Checks.run(check, component, opts)
    end

    # The options, every fault at once, or the kit's findings: nothing renders before.
    defp options(opts, component, faults) do
      unknown = for {key, _} <- opts, key not in @options, do: {[key], :unknown_key}

      component =
        if Macaw.Component.component?(component),
          do: [],
          else: [{[:component], :not_a_component}]

      sets = Keyword.get(opts, :check_sets, [])

      set_faults =
        if is_list(sets),
          do:
            for(
              {set, i} <- Enum.with_index(sets),
              match?({:error, _}, checks(set)),
              do: {[:check_sets, i], {:enum, check_sets()}}
            ),
          else: [{[:check_sets], {:type, :list}}]

      {fixtures, fixture_faults} = Render.fixtures(Keyword.get(opts, :fixtures, [%{}]))

      opts = [
        fixtures: fixtures,
        check_sets: sets,
        theme: Keyword.get_lazy(opts, :theme, &Macaw.Layers.Theme.default/0),
        size: Keyword.get(opts, :size, {640, 400}),
        now: Keyword.get_lazy(opts, :now, fn -> DateTime.utc_now() end)
      ]

      context = if fixture_faults == [], do: Render.context_faults(opts), else: []

      case faults ++ unknown ++ component ++ set_faults ++ fixture_faults ++ context do
        [] ->
          {:ok, opts}

        faults ->
          faults |> Macaw.Base.Fault.sort() |> Enum.map(&{:kit, {{"options", nil, nil}, &1}})
      end
    end

    @doc "A finding as a line a person reads."
    @spec format(finding()) :: String.t()
    def format({:kit, {{"options", nil, nil}, fault}}),
      do:
        "kit: " <>
          Macaw.Base.Fault.format(fault,
            root: "options",
            words: [&kit_words/1, &Macaw.Layers.Words.words/1]
          )

    def format({check, {{fixture, kind, mode}, what}}) do
      where =
        [fixture, kind && inspect(kind), mode && to_string(mode)]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(", ")

      "#{check} (#{where}): #{words(what)}"
    end

    defp words(:no_nav), do: "a navigation render has no <nav>"
    defp words({:unnamed_nav, el}), do: "#{el} has no aria-label or aria-labelledby"
    defp words({:link_without_href, el}), do: "#{el} is a link without href"

    defp words({:menu_role, el}),
      do: "#{el} has role=menu; navigation is a disclosure, never a menu"

    defp words(:no_control), do: "a control render has no real form control"

    defp words(:no_container_pattern),
      do: "a container render follows no tab, disclosure or dialog pattern"

    defp words(:empty), do: "renders nothing"
    defp words(:canvas), do: "draws a <canvas> outside live mode"

    defp words({:block_element, el}),
      do: "#{el} is no phrasing content, so the inline component breaks the line it sits in"

    defp words({:interactive, el}),
      do: "#{el} is interactive inside an inline component, which is read, not operated"

    defp words({:style_attribute, el}), do: "#{el} has a style attribute"
    defp words({:inline_script, el}), do: "#{el} is an inline script"
    defp words({:foreign_load, el, attr}), do: "#{el} loads #{attr} from another origin"
    defp words({:unnamed, el}), do: "#{el} has no accessible name"

    defp words({:unstable, id}),
      do: "the id #{inspect(id)} changes between two renders of one assigns"

    defp words({:blank, state}), do: "the #{state} drawn state renders blank"

    defp words({:bad_order, slot, answer}),
      do: "order for #{inspect(slot)} answered #{inspect(answer)}"

    defp words({:unresolved_order, slot, answer}),
      do:
        "order for #{inspect(slot)} can't be resolved by the fixture's bindings: #{inspect(answer)}"

    defp words({:budget_falls, slot, size, {one, two}}),
      do:
        "budget for #{inspect(slot)} at #{inspect(size)} fell from #{inspect(one)} at ratio 1 to #{inspect(two)} at ratio 2"

    defp words({:reducer_falls, slot, size, {one, two}}),
      do:
        "reducer for #{inspect(slot)} at #{inspect(size)} fell from #{inspect(one)} at ratio 1 to #{inspect(two)} at ratio 2"

    defp words({:bad_budget, slot, size, answer}),
      do: "budget for #{inspect(slot)} at #{inspect(size)} answered #{inspect(answer)}"

    defp words({:unrenamable, slot, faults}),
      do:
        "the delivery for #{inspect(slot)} can't be rebuilt with its fields renamed: #{inspect(faults)}"

    defp words({:no_schema, slot}),
      do:
        "the delivery for #{inspect(slot)} names a schema version, but the fixture gives no schema for it: the check would see only the component's fallback"

    defp words({:schema_mismatch, slot, given, delivered}),
      do:
        "the fixture's schema for #{inspect(slot)} is version #{String.slice(given, 0, 12)}, but its delivery was produced under #{String.slice(delivered, 0, 12)}"

    defp words(:impure_value), do: "equal inputs give different values"

    defp words(:impure_init),
      do: "initialized again from equal values, it answers different values"

    defp words(:impure_tick), do: "a tick at equal ms from equal values answers different values"

    defp words({:unpaired_tick, missing}),
      do: "exports one tick callback without the other, #{missing}, so it is never ticked"

    defp words({:unticked_clock, missing}),
      do: "exports clock/2 without #{Enum.join(missing, " and ")}, so its ease never moves on"

    defp words({:bad_tick_interval, answer}),
      do: "tick_interval answered #{inspect(answer)}, not a positive integer or nil"

    defp words({:unanswered_request, name}),
      do: "declares the request #{inspect(name)} but has no request/2"

    defp words({:bad_request, name, answer}),
      do: "request #{inspect(name)} answered #{inspect(answer)}, not {answer, value}"

    defp words({:impure_request, name}),
      do: "request #{inspect(name)} answers differently for equal inputs"

    defp words({:bad_segments, faults}),
      do:
        "segments/1 answered no drawing: " <>
          Enum.map_join(faults, "; ", &Macaw.Component.format_fault/1)

    defp words(:impure_segments), do: "segments/1 answers differently for equal values"

    defp words({:no_stream, kind}),
      do: "the #{inspect(kind)} socketless render carries no stream element for its instance"

    defp words({:streams, kind, n}),
      do: "the #{inspect(kind)} socketless render carries #{n} stream elements for its instance"

    defp words({:stream_token, rendered, answered}),
      do: "the stream element's token is #{inspect(rendered)}, segments/1's #{inspect(answered)}"

    defp words({:stream_keys, rendered, answered}),
      do: "the stream element's keys are #{inspect(rendered)}, segments/1's #{inspect(answered)}"

    defp words({:stream_segment, key, field}),
      do: "segment #{inspect(key)}'s #{field} in markup is not segments/1's"

    defp words({:ignores_binding, slot}),
      do: "does not read the fields bound in #{inspect(slot)} from the context's bindings"

    defp words({:event_wire, el}),
      do: "#{el} carries the event wire (phx-click or phx-value-) where events are inert"

    defp words({:bad_event_payload, text}),
      do: "an event wire's payload is not the event as JSON: #{inspect(text)}"

    defp words({:undeclared_event, name}),
      do: "emits #{inspect(name)}, which its declarations don't declare"

    defp words({:foreign_instance, id}),
      do: "an event wire names instance #{inspect(id)}, not its context's"

    defp words({:changed_under, {:selection, nil}}),
      do: "renders otherwise under selection: nil than in a context built without it"

    defp words({:bad_prepare, faults}),
      do:
        "prepare/2 answered no data: " <>
          Enum.map_join(faults, "; ", &Macaw.Component.format_fault/1)

    defp words(:impure_prepare), do: "prepare/2 answers differently for equal inputs"

    defp words({:prepare_reads, field}),
      do:
        "prepare/2 answers differently when the context's #{field} changes, " <>
          "which doesn't hold for a placement's life"

    defp words(:prepared_differs),
      do: "renders otherwise given prepared: nil than given what prepare/2 answered"

    defp words(:held_differs),
      do: "renders other bytes given held rows than given held: nil, which draws them"

    defp words(other), do: inspect(other)

    defp kit_words(:not_a_component), do: "is not a component: it doesn't use Macaw.Component"
    defp kit_words(_other), do: nil

    @doc """
    Writes one test per check, then per check of each set in `check_sets:`, in a
    `describe` block, each failing with its findings. Takes `component:` (required) and the
    options of `check/2`.
    """
    defmacro __using__(opts) do
      {component, opts} = Keyword.pop(opts, :component)
      component || raise ArgumentError, "use Macaw.Component.Conformance needs component:"

      for {key, _} <- opts, key not in @options do
        raise ArgumentError,
              "unknown option #{inspect(key)}; the kit takes #{inspect([:component | @options])}"
      end

      quote bind_quoted: [component: component, opts: opts, checks: @checks] do
        sets = Keyword.get(opts, :check_sets, [])

        all =
          checks ++
            Enum.flat_map(sets, fn set ->
              case Macaw.Component.Conformance.checks(set) do
                {:ok, set_checks} ->
                  set_checks

                {:error, _faults} ->
                  raise ArgumentError,
                        "#{inspect(set)} is not a check set; the sets are " <>
                          inspect(Macaw.Component.Conformance.check_sets())
              end
            end)

        @macaw_component component
        @macaw_opts opts

        describe "#{inspect(component)} conforms" do
          for check <- all do
            @macaw_check check
            test "#{check}" do
              findings =
                Macaw.Component.Conformance.check(@macaw_check, @macaw_component, @macaw_opts)

              if findings != [] do
                flunk(Enum.map_join(findings, "\n", &Macaw.Component.Conformance.format/1))
              end
            end
          end
        end
      end
    end
  end
end
