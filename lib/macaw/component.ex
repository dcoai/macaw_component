defmodule Macaw.Component do
  @moduledoc """
  The component contract (spec/01): the behavior every Macaw component implements, and
  the dispatch functions a host reaches a component through.

      defmodule MyApp.Cards do
        use Macaw.Component, name: "my_app.cards", kinds: [:content]

        @impl true
        def declarations(_settings), do: {:ok, reading: :scan}

        @impl true
        def render(:content, _assigns), do: {:safe, ~s(<ul class="cards"></ul>)}
      end

  **Static declarations** are `use`'s options (`name:`, `kinds:`, `hooks:`, `assets:`,
  `inline:`) and `parameters/0`; **configured declarations** are `declarations/1`'s answer, built by
  `Macaw.Component.Declarations.new/2`. The dispatch functions answer values: a
  component's bad answer is an error, never a raise. A component's own raise in `render/2`
  or a transition is its host's process's to take (spec/02 §6).

  The contract is unstable until two implementers pass its kit (spec/00 §3).
  """

  alias Macaw.Component.{Declarations, Slot}
  alias Macaw.Data.{Parameter, Schema}
  alias Macaw.Data.Source.Order

  @kinds [:navigation, :content, :control, :container]

  @observations [
    :view,
    :dwell,
    :hover_item,
    :focus_item,
    :activate,
    :select,
    :brush,
    :copy,
    :scroll_into_view
  ]

  @transitions [init: 2, delivery: 3, size: 2, bound: 3]

  @typedoc "A kind a component renders as (spec/01 §2)."
  @type kind :: :navigation | :content | :control | :container

  @typedoc """
  A row order as a component asks for it (spec/01 §1.4): each key's field a name of the
  schema's or `{:role, name}`, a role of the slot, the first key deciding first.
  """
  @type order :: [{Schema.name() | {:role, String.t()}, :asc | :desc}]

  @typedoc """
  How a slot's rows may be reduced (spec/01 §1.4), the request's `reduce:`: a reducer by
  name and its own count, `:none` for never, or `nil` for the host's default.
  """
  @type reducer :: {String.t(), pos_integer()} | :none | nil

  @typedoc "A fault: the path to the value, and why."
  @type fault :: {list(), term()}

  @typedoc "A contained component's value (spec/02 §7)."
  @type value :: term()

  @typedoc """
  What a hook asks its contained value (spec/02 §7.3): the name of one of the component's
  declared `requests`, and the payload the hook sent.
  """
  @type request :: {name :: String.t(), payload :: term()}

  @typedoc """
  One segment of a contained value's drawing (spec/02 §7.6): `{key, token, bytes}`, the
  segment's key, the token of the drawing it last changed in, and its bytes, raw.
  """
  @type segment :: {key :: String.t(), token :: String.t(), iodata()}

  @typedoc "A contained value's drawing (spec/02 §7.6): its token and its segments in order."
  @type drawing :: {token :: String.t(), [segment()]}

  @callback parameters() :: %{String.t() => Parameter.t()}
  @callback declarations(settings :: %{String.t() => term()}) ::
              {:ok, keyword() | map()} | {:error, [fault()]}
  @callback render(kind(), assigns :: map()) :: Phoenix.HTML.Safe.t()
  @callback budget(slot :: String.t(), settings :: map(), size :: {number(), number()}) ::
              pos_integer() | nil
  @callback order(slot :: String.t(), settings :: map()) :: order()
  @callback reducer(slot :: String.t(), settings :: map(), size :: {number(), number()}) ::
              reducer()
  @callback budget(
              slot :: String.t(),
              settings :: map(),
              size :: {number(), number()},
              Macaw.Component.Context.t()
            ) :: pos_integer() | nil
  @callback reducer(
              slot :: String.t(),
              settings :: map(),
              size :: {number(), number()},
              Macaw.Component.Context.t()
            ) :: reducer()
  @callback variables(settings :: map()) ::
              {:ok, %{String.t() => Parameter.t()}} | {:error, [fault()]}
  @callback init(settings :: map(), Macaw.Component.Context.t()) :: value()
  @callback delivery(value(), slot :: String.t(), Macaw.Data.Delivery.t()) :: value()
  @callback size(value(), {number(), number()}) :: value()
  @callback bound(value(), name :: String.t(), new :: term()) :: value()
  @callback init(settings :: map(), Macaw.Component.Context.t(), from :: value()) :: value()
  @callback tick_interval(value()) :: pos_integer() | nil
  @callback tick(value(), ms :: integer()) :: value()
  @callback clock(value(), ms :: integer()) :: value()
  @callback request(value(), request()) :: {answer :: term(), value()}
  @callback segments(value()) :: drawing()
  @callback prepare(settings :: map(), Macaw.Component.Context.t()) ::
              {:ok, term()} | {:error, [fault()]}

  @optional_callbacks budget: 3,
                      budget: 4,
                      order: 2,
                      reducer: 3,
                      reducer: 4,
                      variables: 1,
                      init: 2,
                      delivery: 3,
                      size: 2,
                      bound: 3,
                      init: 3,
                      tick_interval: 1,
                      tick: 2,
                      clock: 2,
                      request: 2,
                      segments: 1,
                      prepare: 2

  defmacro __using__(opts) do
    info =
      case Macaw.Component.Compile.options(opts, __CALLER__) do
        {:ok, info} -> info
        {:error, message} -> raise ArgumentError, message
      end

    files = Macaw.Component.Compile.hook_files(info.hooks, __CALLER__)

    quote do
      @behaviour Macaw.Component
      @before_compile Macaw.Component.Compile
      @__macaw_kinds__ unquote(info.kinds)

      for file <- unquote(files), do: @external_resource(file)

      @doc false
      def __component__, do: unquote(Macro.escape(info))

      @impl Macaw.Component
      def parameters, do: %{}

      @impl Macaw.Component
      def declarations(_settings), do: {:ok, []}

      defoverridable parameters: 0, declarations: 1
    end
  end

  @doc "The kinds a component may render as, in order."
  @spec kinds() :: [kind(), ...]
  def kinds, do: @kinds

  @doc "The closed observation vocabulary, in order (spec/01 §1.6)."
  @spec observations() :: [atom(), ...]
  def observations, do: @observations

  @doc "A contained component's four transitions, as `{name, arity}`."
  @spec transitions() :: keyword(non_neg_integer())
  def transitions, do: @transitions

  @doc "Whether a module is loaded and uses `Macaw.Component`."
  @spec component?(module()) :: boolean()
  def component?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__component__, 0)
  end

  @doc """
  A component's static declarations, `%{name, kinds, hooks, assets, inline}`, or `:error`
  for a module that is not a component. `inline` is whether it renders phrasing content
  (spec/01 §1, 02 §5.1).
  """
  @spec info(module()) :: {:ok, map()} | :error
  def info(module) when is_atom(module) do
    if component?(module), do: {:ok, module.__component__()}, else: :error
  end

  @doc """
  A component's parameters, each checked by `Macaw.Data.Parameter.check/1`, named by a
  non-empty string, and, when bindable, with a default (spec/01 §1.1). Every fault at once,
  its path from the parameter's name.
  """
  @spec parameters(module()) :: {:ok, map()} | {:error, [fault(), ...]}
  def parameters(module) do
    case module.parameters() do
      parameters when is_map(parameters) ->
        parameters |> Enum.flat_map(&parameter_faults/1) |> answer(parameters)

      other ->
        {:error, [{[], {:bad_parameters, other}}]}
    end
  end

  defp parameter_faults({name, parameter}) do
    named = if is_binary(name) and name != "", do: [], else: [{[name], :bad_name}]

    checked =
      case Parameter.check(parameter) do
        :ok -> []
        {:error, faults} -> for {path, reason} <- faults, do: {[name | path], reason}
      end

    bindable =
      if is_map(parameter) and Map.get(parameter, :bindable) == true and
           not Map.has_key?(parameter, :default),
         do: [{[name], :bindable_without_default}],
         else: []

    named ++ checked ++ bindable
  end

  @doc """
  Given settings checked against the component's parameters, defaults filled in
  (`Macaw.Data.Parameter.validate/2`). For a component with `variables/1`, a qualified
  name given (`"<qualifier>.<variable>"`, no parameter's name) is checked against
  `variables/2`'s parameter of that name as a literal, its type and values, and kept; one
  it doesn't answer is `:unknown_param`. Qualified names aren't filled in: one not given
  holds the document's own value. They are checked once the parameters' settings pass,
  since the variables follow from those.
  """
  @spec settings(module(), map()) :: {:ok, map()} | {:error, [fault(), ...]}
  def settings(module, given) when is_map(given) do
    with {:ok, parameters} <- parameters(module) do
      {qualified, own} = qualified_given(module, parameters, given)

      with {:ok, settings} <- Parameter.validate(parameters, own) do
        literal_variables(module, parameters, settings, qualified)
      end
    end
  end

  # The qualified names given, apart from the parameters' own, for a component with
  # variables/1; for one without, every name is its parameters', so an unknown one is
  # reported with every other fault.
  defp qualified_given(module, parameters, given) do
    if exported?(module, :variables, 1) do
      Map.split_with(given, fn {name, _} ->
        not Map.has_key?(parameters, name) and qualified?(name)
      end)
    else
      {%{}, given}
    end
  end

  defp literal_variables(_module, _parameters, settings, qualified)
       when map_size(qualified) == 0,
       do: {:ok, settings}

  defp literal_variables(module, parameters, settings, qualified) do
    with {:ok, variables} <- variables_of(module, parameters, settings) do
      unknown =
        for name <- Map.keys(qualified),
            not Map.has_key?(variables, name),
            do: {[name], :unknown_param}

      known = Map.take(qualified, Map.keys(variables))

      case Parameter.validate(Map.take(variables, Map.keys(known)), known) do
        {:ok, values} -> answer(unknown, Map.merge(settings, values))
        {:error, faults} -> answer(unknown ++ faults, settings)
      end
    end
  end

  @doc """
  The component's configured declarations for given settings: the settings validated, then
  `declarations/1` called with every bindable parameter at its default and no qualified
  parameter (spec/01 §1.1), and its answer built by `Macaw.Component.Declarations.new/2`.
  """
  @spec declarations(module(), map()) :: {:ok, Declarations.t()} | {:error, [fault(), ...]}
  def declarations(module, given) when is_map(given) do
    with {:ok, parameters} <- parameters(module),
         {:ok, settings} <- settings(module, given) do
      case module.declarations(fixed(parameters, settings)) do
        {:ok, answer} when is_list(answer) or is_map(answer) -> Declarations.new(answer, module)
        {:error, [_ | _] = faults} -> {:error, faults}
        other -> {:error, [{[], {:bad_declarations, other}}]}
      end
    end
  end

  @doc """
  A slot's row budget in the context the instance renders in, at the context's size
  (spec/01 §1.4): the component's `budget/4` when it has one, handed the size and the
  context, whose pixel ratio it reads, else its `budget/3`, handed the size alone, at
  ratio 1. `{:ok, nil}` for a component without either, else `{:ok, rows}` for a positive
  integer or `nil`, and `{:error, {:bad_budget, answer}}` otherwise.
  """
  @spec budget(module(), String.t(), map(), Macaw.Component.Context.t()) ::
          {:ok, pos_integer() | nil} | {:error, {:bad_budget, term()}}
  def budget(module, slot, settings, %Macaw.Component.Context{} = context) when is_binary(slot) do
    case at_ratio(module, :budget, [slot, settings], context) do
      :none -> {:ok, nil}
      {:ok, rows} when (is_integer(rows) and rows > 0) or is_nil(rows) -> {:ok, rows}
      {:ok, other} -> {:error, {:bad_budget, other}}
    end
  end

  @doc """
  How a slot's rows may be reduced in the context the instance renders in (spec/01 §1.4),
  the `reduce:` a host puts in the slot's request: the component's `reducer/4` when it
  has one, handed the context's size and the context, else its `reducer/3`, handed the size
  alone, at ratio 1. `{:ok, nil}` for a component without either, else `{:ok, answer}` for
  `{name, count}` (a non-empty name and a positive integer), `:none` or `nil`, and
  `{:error, {:bad_reducer, answer}}` otherwise. Whether the name is a registered reducer
  is the host's to judge, where its registry is.
  """
  @spec reducer(module(), String.t(), map(), Macaw.Component.Context.t()) ::
          {:ok, reducer()} | {:error, {:bad_reducer, term()}}
  def reducer(module, slot, settings, %Macaw.Component.Context{} = context)
      when is_binary(slot) do
    case at_ratio(module, :reducer, [slot, settings], context) do
      :none ->
        {:ok, nil}

      {:ok, answer} when answer in [nil, :none] ->
        {:ok, answer}

      {:ok, {name, count} = answer}
      when is_binary(name) and name != "" and is_integer(count) and count > 0 ->
        {:ok, answer}

      {:ok, other} ->
        {:error, {:bad_reducer, other}}
    end
  end

  # A slot callback in a context (spec/01 §1.4): its context-taking arity when the
  # component defines it, handed the context's size and the context, else its size-only
  # one, handed the size, so it reads ratio 1; `:none` for a component with neither.
  defp at_ratio(module, name, args, %Macaw.Component.Context{size: size} = context) do
    cond do
      exported?(module, name, 4) -> {:ok, apply(module, name, args ++ [size, context])}
      exported?(module, name, 3) -> {:ok, apply(module, name, args ++ [size])}
      true -> :none
    end
  end

  @doc """
  The qualified parameters of a component's document parameter (spec/01 §1.1): the
  settings validated by `settings/2`, then `variables/1` called with every bindable
  parameter at its default and no qualified one, as `declarations/1` is. `{:ok, %{}}` for a
  component without `variables/1`; else `{:ok, parameters}`, each name
  `"<qualifier>.<variable>"`, each parameter checked by `Macaw.Data.Parameter.check/1`
  and answered with `bindable` set: `true` when it has a default and a type other than
  `:term`, else `false`. A component with `variables/1` and no `{:document, type}`
  parameter is `{:error, [{[], :no_document}]}`; a name that is no qualified name
  `:not_qualified` at it, one a parameter has `:shadows_parameter`; an answer of neither
  shape `{:error, [{[], {:bad_variables, answer}}]}`; the component's own faults (a document
  that doesn't validate) pass through.
  """
  @spec variables(module(), map()) ::
          {:ok, %{String.t() => Parameter.t()}} | {:error, [fault(), ...]}
  def variables(module, given) when is_map(given) do
    with {:ok, parameters} <- parameters(module),
         {:ok, settings} <- settings(module, given) do
      variables_of(module, parameters, settings)
    end
  end

  defp variables_of(module, parameters, settings) do
    cond do
      not exported?(module, :variables, 1) ->
        {:ok, %{}}

      not Enum.any?(parameters, &match?({_, %{type: {:document, _}}}, &1)) ->
        {:error, [{[], :no_document}]}

      true ->
        case module.variables(fixed(parameters, settings)) do
          {:ok, %{} = variables} when not is_struct(variables) ->
            checked_variables(variables, parameters)

          {:error, [_ | _] = faults} ->
            {:error, faults}

          other ->
            {:error, [{[], {:bad_variables, other}}]}
        end
    end
  end

  defp checked_variables(variables, parameters) do
    faults =
      Enum.flat_map(variables, fn {name, parameter} ->
        named =
          cond do
            not qualified?(name) -> [{[name], :not_qualified}]
            Map.has_key?(parameters, name) -> [{[name], :shadows_parameter}]
            true -> []
          end

        checked =
          case Parameter.check(parameter) do
            :ok -> []
            {:error, faults} -> for {path, reason} <- faults, do: {[name | path], reason}
          end

        named ++ checked
      end)

    answer(
      faults,
      Map.new(variables, fn {name, parameter} ->
        {name, Map.put(parameter, :bindable, bindable_variable?(parameter))}
      end)
    )
  end

  defp bindable_variable?(parameter),
    do: Map.has_key?(parameter, :default) and parameter.type != :term

  # "<qualifier>.<variable>": a dot with a non-empty name on each side.
  defp qualified?(name) when is_binary(name) do
    case String.split(name, ".", parts: 2) do
      [qualifier, variable] -> qualifier != "" and variable != ""
      [_name] -> false
    end
  end

  defp qualified?(_name), do: false

  # Settings as declarations/1 and variables/1 take them: the parameters' own, every
  # bindable one at its default (spec/01 §1.1).
  defp fixed(parameters, settings) do
    own = Map.take(settings, Map.keys(parameters))

    for {name, %{bindable: true, default: default}} <- parameters,
        into: own,
        do: {name, default}
  end

  @doc """
  A cell's settings as a document writes them (spec/01 §1.1): each value a literal or a
  binding to a state source, `{:state, name}`, checked against the component's parameters
  and its qualified parameters (`variables/2`), and each binding against `states`, the
  declared state sources by name, each `%{type: type}` with an optional `values` list.
  `{:ok, bound}`, each bound parameter's state source by parameter, or every fault at once,
  each at `[param]`:

  - the literals as `settings/2` judges them, first, since the variables follow from them;
  - a parameter or qualified name the component doesn't have, `:unknown_param`;
  - a state source not in `states`, `{:unknown_state, name}`;
  - a parameter not `bindable`, or a qualified parameter of type `:term`,
    `{:not_bindable, param}`; a qualified parameter without a default,
    `:bindable_without_default`;
  - a state of another type, `{:state_type, name, state_type, param_type}`;
  - for a parameter with `values`, a state whose `values` are absent or not all among them,
    `{:state_values, name}`.
  """
  @spec bind(module(), map(), %{String.t() => map()}) ::
          {:ok, %{String.t() => String.t()}} | {:error, [fault(), ...]}
  def bind(module, written, states) when is_map(written) and is_map(states) do
    {bound, literals} = Map.split_with(written, &match?({_, {:state, _}}, &1))

    with {:ok, parameters} <- parameters(module),
         {:ok, settings} <- settings(module, literals),
         {:ok, variables} <- variables_of(module, parameters, settings) do
      bound
      |> Enum.flat_map(fn {param, {:state, state}} ->
        for reason <- binding_faults(param, state, parameters, variables, states),
            do: {[param], reason}
      end)
      |> answer(Map.new(bound, fn {param, {:state, state}} -> {param, state} end))
    end
  end

  defp binding_faults(param, state, parameters, variables, states) do
    found =
      case {Map.fetch(parameters, param), Map.fetch(variables, param)} do
        {{:ok, parameter}, _} -> {:own, parameter}
        {:error, {:ok, parameter}} -> {:qualified, parameter}
        {:error, :error} -> :unknown
      end

    case {found, Map.fetch(states, state)} do
      {:unknown, _} ->
        [:unknown_param]

      {_found, :error} ->
        [{:unknown_state, state}]

      {{kind, parameter}, {:ok, source}} ->
        bindable_faults(param, kind, parameter) ++ state_faults(state, source, parameter)
    end
  end

  defp bindable_faults(param, :qualified, %{type: :term}), do: [{:not_bindable, param}]

  defp bindable_faults(_param, :qualified, parameter),
    do: if(Map.has_key?(parameter, :default), do: [], else: [:bindable_without_default])

  defp bindable_faults(param, :own, parameter),
    do: if(Map.get(parameter, :bindable) == true, do: [], else: [{:not_bindable, param}])

  defp state_faults(state, %{type: state_type} = source, %{type: type} = parameter) do
    typed = if state_type == type, do: [], else: [{:state_type, state, state_type, type}]

    valued =
      case {Map.get(parameter, :values), Map.get(source, :values)} do
        {nil, _held} ->
          []

        {values, [_ | _] = held} ->
          if held -- values == [], do: [], else: [{:state_values, state}]

        {_values, _none} ->
          [{:state_values, state}]
      end

    typed ++ valued
  end

  @doc """
  The row order a slot asks its source for (spec/01 §1.4): `{:ok, []}` for a component
  without `order/2`, else `{:ok, order}`, and `{:error, {:bad_order, answer}}` otherwise.
  An order's field keys are of `Macaw.Data.Source.Order`'s shape (`{field, :asc | :desc}`,
  each field once); a role key, `{{:role, name}, direction}`, names a role the slot
  declares for these settings, once, of one field and of types that have an order.

  A host doesn't put this answer in a request: `resolve_order/4` answers it in fields. A
  field-keyed order never asks for the declarations.
  """
  @spec order(module(), String.t(), map()) :: {:ok, order()} | {:error, {:bad_order, term()}}
  def order(module, slot, settings) when is_binary(slot) do
    with {:ok, order, _requires} <- asked_order(module, slot, settings), do: {:ok, order}
  end

  @doc """
  The order a slot's request takes (spec/01 §1.4): `order/3`'s answer in fields, for
  `bindings`, the slot's resolved binding (`Slot.resolve/3`). A role key takes its role's
  field, so an unbound `window` role reads the window field; an optional role left unbound
  drops its key; a key on a field an earlier key names is dropped, since it can decide
  nothing. A required role absent from `bindings`, or one holding anything but a field's
  name, is `{:error, {:bad_order, answer}}`, as `order/3`'s refusals are.
  """
  @spec resolve_order(module(), String.t(), map(), map()) ::
          {:ok, Order.t()} | {:error, {:bad_order, term()}}
  def resolve_order(module, slot, settings, bindings) when is_binary(slot) and is_map(bindings) do
    with {:ok, order, requires} <- asked_order(module, slot, settings) do
      case fields_of(order, requires, bindings) do
        {:ok, fields} -> {:ok, Enum.uniq_by(fields, fn {f, _dir} -> Schema.spell(f) end)}
        :refused -> {:error, {:bad_order, order}}
      end
    end
  end

  # The checked answer of `order/2`, with the roles of its slot when it names any.
  defp asked_order(module, slot, settings) do
    if exported?(module, :order, 2) do
      answer = module.order(slot, settings)

      case checked_order(answer, module, slot, settings) do
        {:ok, requires} -> {:ok, answer, requires}
        :refused -> {:error, {:bad_order, answer}}
      end
    else
      {:ok, [], %{}}
    end
  end

  defp checked_order(answer, module, slot, settings) when is_list(answer) do
    # `Order.shape/1` knows fields alone, and raises on an improper list.
    with false <- List.improper?(answer),
         {roles, fields} = Enum.split_with(answer, &role_key?/1),
         [] <- Order.shape(fields) do
      checked_roles(roles, module, slot, settings)
    else
      _bad -> :refused
    end
  end

  defp checked_order(_answer, _module, _slot, _settings), do: :refused

  defp role_key?({{:role, _name}, _direction}), do: true
  defp role_key?(_key), do: false

  defp checked_roles([], _module, _slot, _settings), do: {:ok, %{}}

  defp checked_roles(keys, module, slot, settings) do
    with {:ok, %{slots: %{^slot => %{requires: requires}}}} <- declarations(module, settings),
         names = Enum.map(keys, fn {{:role, name}, _direction} -> name end),
         true <- names == Enum.uniq(names),
         true <- Enum.all?(keys, &role_key_of?(&1, requires)) do
      {:ok, requires}
    else
      _refused -> :refused
    end
  end

  defp role_key_of?({{:role, name}, direction}, requires) when direction in [:asc, :desc] do
    case requires do
      %{^name => requirement} -> Slot.orderable?(requirement)
      _undeclared -> false
    end
  end

  defp role_key_of?(_key, _requires), do: false

  defp fields_of(order, requires, bindings) do
    order
    |> Enum.reduce_while([], fn key, fields ->
      case field_of(key, requires, bindings) do
        {:ok, field} -> {:cont, [field | fields]}
        :dropped -> {:cont, fields}
        :refused -> {:halt, :refused}
      end
    end)
    |> case do
      :refused -> :refused
      fields -> {:ok, Enum.reverse(fields)}
    end
  end

  defp field_of({{:role, name}, direction}, requires, bindings) do
    case {Map.fetch(bindings, name), requires[name].optional} do
      {{:ok, field}, _optional} when is_binary(field) and field != "" -> {:ok, {field, direction}}
      {:error, true} -> :dropped
      _no_field -> :refused
    end
  end

  defp field_of(key, _requires, _bindings), do: {:ok, key}

  @doc """
  The data a placement prepares for its renders (spec/01 §1, 02 §1): the component's
  `prepare/2`, handed the validated settings and the context, run by the host once per
  placement at validation and again when the settings or a stable field of the context
  (`Macaw.Component.Context.stable_fields/0`) change; its data reaches every render as the
  `prepared` assign. `{:ok, nil}` for a component without `prepare/2`; else `{:ok, data}`
  for `{:ok, data}`, the component's own `{:error, faults}` as given, and
  `{:error, [{[], {:bad_prepare, answer}}]}` for an answer of neither shape, or faults that
  are no `{path, reason}` pairs with a list for a path.
  """
  @spec prepare(module(), map(), Macaw.Component.Context.t()) ::
          {:ok, term()} | {:error, [fault(), ...]}
  def prepare(module, settings, %Macaw.Component.Context{} = context) when is_map(settings) do
    if exported?(module, :prepare, 2) do
      case module.prepare(settings, context) do
        {:ok, data} ->
          {:ok, data}

        {:error, [_ | _] = faults} = error ->
          if faults?(faults), do: error, else: {:error, [{[], {:bad_prepare, error}}]}

        other ->
          {:error, [{[], {:bad_prepare, other}}]}
      end
    else
      {:ok, nil}
    end
  end

  # A component's own faults: a proper list of `{path, reason}`, each path a list.
  defp faults?(faults) do
    not List.improper?(faults) and
      Enum.all?(faults, &match?({path, _reason} when is_list(path), &1))
  end

  @doc "Whether a module exports every contained transition."
  @spec contained?(module()) :: boolean()
  def contained?(module) do
    Enum.all?(@transitions, fn {name, arity} -> exported?(module, name, arity) end)
  end

  @doc false
  # Whether a module exports a callback, the module loaded first: `function_exported?/3`
  # alone answers false for a module the VM hasn't loaded yet, which would skip an optional
  # callback silently. Every optional callback is asked through it.
  @spec exported?(module(), atom(), arity()) :: boolean()
  def exported?(module, name, arity) do
    Code.ensure_loaded(module)
    function_exported?(module, name, arity)
  end

  @doc "A contained component's `init/2` (spec/02 §7)."
  @spec init(module(), map(), Macaw.Component.Context.t()) :: value()
  def init(module, settings, %Macaw.Component.Context{} = context),
    do: contained!(module).init(settings, context)

  @doc "A contained component's `delivery/3` (spec/02 §7)."
  @spec delivery(module(), value(), String.t(), Macaw.Data.Delivery.t()) :: value()
  def delivery(module, value, slot, delivery),
    do: contained!(module).delivery(value, slot, delivery)

  @doc "A contained component's `size/2` (spec/02 §7)."
  @spec size(module(), value(), {number(), number()}) :: value()
  def size(module, value, size), do: contained!(module).size(value, size)

  @doc "A contained component's `bound/3` (spec/02 §7)."
  @spec bound(module(), value(), String.t(), term()) :: value()
  def bound(module, value, name, new), do: contained!(module).bound(value, name, new)

  @doc """
  A contained component initialized again, given the value it replaces (spec/02 §7.1): its
  `init/3` when it has one, so it carries what still holds (a warm layout, a cache), else
  its `init/2`, starting cold.
  """
  @spec init(module(), map(), Macaw.Component.Context.t(), value()) :: value()
  def init(module, settings, %Macaw.Component.Context{} = context, from) do
    if exported?(contained!(module), :init, 3),
      do: module.init(settings, context, from),
      else: module.init(settings, context)
  end

  @doc """
  The milliseconds a contained value asks to wait for its next tick (spec/02 §7.2):
  `{:ok, nil}` for a component without both `tick_interval/1` and `tick/2`, else
  `{:ok, ms}` for a positive integer or `nil`, and `{:error, {:bad_tick_interval, answer}}`
  otherwise.
  """
  @spec tick_interval(module(), value()) ::
          {:ok, pos_integer() | nil} | {:error, {:bad_tick_interval, term()}}
  def tick_interval(module, value) do
    if ticks?(contained!(module)) do
      case module.tick_interval(value) do
        ms when (is_integer(ms) and ms > 0) or is_nil(ms) -> {:ok, ms}
        other -> {:error, {:bad_tick_interval, other}}
      end
    else
      {:ok, nil}
    end
  end

  @doc """
  A contained value stepped once at the host's monotonic `ms` (spec/02 §7.2). A component
  without both tick callbacks steps nothing: the value as given.
  """
  @spec tick(module(), value(), integer()) :: value()
  def tick(module, value, ms) when is_integer(ms) do
    if ticks?(contained!(module)), do: module.tick(value, ms), else: value
  end

  @doc """
  A contained value given the easing clock (spec/02 §7.4): `ms`, the host's monotonic
  milliseconds, which a host that ticks gives before each batch's inputs. A component
  without `clock/2`, or without both tick callbacks, takes no clock: the value as given.
  """
  @spec clock(module(), value(), integer()) :: value()
  def clock(module, value, ms) when is_integer(ms) do
    if ticks?(contained!(module)) and exported?(module, :clock, 2),
      do: module.clock(value, ms),
      else: value
  end

  defp ticks?(module), do: exported?(module, :tick_interval, 1) and exported?(module, :tick, 2)

  @doc """
  A hook's request answered by its contained value (spec/02 §7.3): `{:ok, {answer, value}}`,
  `{:error, :no_request}` for a component without `request/2`, and
  `{:error, {:bad_request, answer}}` for an answer that is no `{answer, value}` pair.
  """
  @spec request(module(), value(), request()) ::
          {:ok, {term(), value()}} | {:error, :no_request | {:bad_request, term()}}
  def request(module, value, {name, _payload} = request) when is_binary(name) and name != "" do
    if exported?(contained!(module), :request, 2) do
      case module.request(value, request) do
        {answer, value} -> {:ok, {answer, value}}
        other -> {:error, {:bad_request, other}}
      end
    else
      {:error, :no_request}
    end
  end

  @doc """
  A contained value's drawing as raw keyed segments (spec/02 §7.6), the bytes a runtime
  streams in place of the base64 its render carries: `{:ok, {token, segments}}`, `:none`
  for a component without `segments/1`, and `{:error, {:segments, faults}}` for an answer
  that is no drawing, every fault at once, ordered by path: `{[:token], _}`, or
  `{[:segments, i, field], _}` with `field` `:key`, `:token` or `:bytes`, for a name that
  is no string (`{:type, :string}`) or longer than 255 bytes (`{:too_long, 255}`) and bytes
  that are no iodata (`{:type, :iodata}`); `{[:segments, i], {:duplicate_key, key}}` for a
  key a segment before it has; `{[:segments, i], {:type, :segment}}` for an entry that is
  no triple; and `{[], {:type, :drawing}}` for an answer of another shape.
  """
  @spec segments(module(), value()) ::
          {:ok, drawing()} | :none | {:error, {:segments, [fault(), ...]}}
  def segments(module, value) do
    if exported?(contained!(module), :segments, 1),
      do: drawing(module.segments(value)),
      else: :none
  end

  @max_name 255

  defp drawing({_token, segments} = drawing) when is_list(segments) do
    if List.improper?(segments), do: not_drawing(), else: drawing_faults(drawing)
  end

  defp drawing(_other), do: not_drawing()

  defp not_drawing, do: {:error, {:segments, [{[], {:type, :drawing}}]}}

  defp drawing_faults({token, segments} = drawing) do
    {faults, _keys} =
      segments
      |> Enum.with_index()
      |> Enum.reduce({name([:token], token), MapSet.new()}, &segment_faults/2)

    case faults do
      [] -> {:ok, drawing}
      faults -> {:error, {:segments, Enum.sort_by(faults, &elem(&1, 0))}}
    end
  end

  defp segment_faults({{key, token, bytes}, i}, {faults, keys}) do
    at = [:segments, i]
    duplicate = if MapSet.member?(keys, key), do: [{at, {:duplicate_key, key}}], else: []

    found =
      name(at ++ [:key], key) ++
        name(at ++ [:token], token) ++ iodata(at ++ [:bytes], bytes) ++ duplicate

    {faults ++ found, MapSet.put(keys, key)}
  end

  defp segment_faults({_other, i}, {faults, keys}),
    do: {faults ++ [{[:segments, i], {:type, :segment}}], keys}

  # A drawing's token or a segment's key or token: a string of 1 to 255 bytes, as a
  # runtime's frame header holds it.
  defp name(path, value) when is_binary(value) and value != "" do
    if byte_size(value) <= @max_name, do: [], else: [{path, {:too_long, @max_name}}]
  end

  defp name(path, _value), do: [{path, {:type, :string}}]

  defp iodata(path, bytes), do: if(iodata?(bytes), do: [], else: [{path, {:type, :iodata}}])

  # Whether a term is iodata, walked without raising, as `IO.iodata_length/1` reads it.
  defp iodata?(bytes) when is_binary(bytes), do: true
  defp iodata?([]), do: true

  defp iodata?([byte | rest]) when is_integer(byte) and byte >= 0 and byte <= 255,
    do: iodata_tail?(rest)

  defp iodata?([part | rest]) when is_binary(part) or is_list(part),
    do: iodata?(part) and iodata_tail?(rest)

  defp iodata?(_other), do: false

  defp iodata_tail?(tail) when is_binary(tail), do: true
  defp iodata_tail?(tail) when is_list(tail), do: iodata?(tail)
  defp iodata_tail?(_other), do: false

  # The core calls the transitions only on a module contained?/1 holds for; another is the
  # caller's bug, refused by name (an :invariant of ci/raises_allowlist.exs).
  defp contained!(module) do
    contained?(module) ||
      raise ArgumentError,
            "#{inspect(module)} is not a contained component: it lacks the transitions " <>
              "init/2, delivery/3, size/2 and bound/3 (spec/02 §7)"

    module
  end

  @doc "A fault as a line a person reads."
  @spec format_fault(fault()) :: String.t()
  def format_fault({[], reason}), do: words(reason)
  def format_fault({path, reason}), do: "#{Enum.map_join(path, ".", &step/1)}: #{words(reason)}"

  defp step(key) when is_binary(key), do: key
  defp step(key) when is_atom(key), do: Atom.to_string(key)
  defp step(key), do: inspect(key)

  defp words(:unknown_key), do: "is not a key here"
  defp words(:bad_name), do: "is not a non-empty string"
  defp words(:required), do: "is required"
  defp words(:bindable_without_default), do: "is bindable, so it needs a default"
  defp words(:not_contained), do: "is answered by a contained value: needs isolation: :contained"
  defp words({:duplicate, name}), do: "#{inspect(name)} is declared twice"
  defp words({:missing, list}) when is_list(list), do: "lacks #{inspect(list)}"
  defp words({:bad_declarations, other}), do: "declarations/1 answered #{inspect(other)}"
  defp words({:bad_parameters, other}), do: "parameters/0 answered #{inspect(other)}"
  defp words({:bad_prepare, other}), do: "prepare/2 answered #{inspect(other)}"
  defp words(reason), do: inspect(reason)

  @doc false
  # Every fault at once, ordered by path, or the value.
  @spec answer([fault()], term()) :: {:ok, term()} | {:error, [fault(), ...]}
  def answer([], value), do: {:ok, value}
  def answer(faults, _value), do: {:error, Enum.sort_by(faults, &elem(&1, 0))}
end
