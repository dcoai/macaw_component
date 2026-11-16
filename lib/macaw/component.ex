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

  **Static declarations** are `use`'s options (`name:`, `kinds:`, `hooks:`, `assets:`)
  and `parameters/0`; **configured declarations** are `declarations/1`'s answer, built by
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

  @typedoc "A fault: the path to the value, and why."
  @type fault :: {list(), term()}

  @typedoc "A contained component's value (spec/02 §7)."
  @type value :: term()

  @typedoc """
  What a hook asks its contained value (spec/02 §7.3): the name of one of the component's
  declared `requests`, and the payload the hook sent.
  """
  @type request :: {name :: String.t(), payload :: term()}

  @callback parameters() :: %{String.t() => Parameter.t()}
  @callback declarations(settings :: %{String.t() => term()}) ::
              {:ok, keyword() | map()} | {:error, [fault()]}
  @callback render(kind(), assigns :: map()) :: Phoenix.HTML.Safe.t()
  @callback budget(slot :: String.t(), settings :: map(), size :: {number(), number()}) ::
              pos_integer() | nil
  @callback order(slot :: String.t(), settings :: map()) :: order()
  @callback init(settings :: map(), Macaw.Component.Context.t()) :: value()
  @callback delivery(value(), slot :: String.t(), Macaw.Data.Delivery.t()) :: value()
  @callback size(value(), {number(), number()}) :: value()
  @callback bound(value(), name :: String.t(), new :: term()) :: value()
  @callback init(settings :: map(), Macaw.Component.Context.t(), from :: value()) :: value()
  @callback tick_interval(value()) :: pos_integer() | nil
  @callback tick(value(), ms :: integer()) :: value()
  @callback clock(value(), ms :: integer()) :: value()
  @callback request(value(), request()) :: {answer :: term(), value()}

  @optional_callbacks budget: 3,
                      order: 2,
                      init: 2,
                      delivery: 3,
                      size: 2,
                      bound: 3,
                      init: 3,
                      tick_interval: 1,
                      tick: 2,
                      clock: 2,
                      request: 2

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
  A component's static declarations, `%{name, kinds, hooks, assets}`, or `:error` for a
  module that is not a component.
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
  (`Macaw.Data.Parameter.validate/2`).
  """
  @spec settings(module(), map()) :: {:ok, map()} | {:error, [fault(), ...]}
  def settings(module, given) when is_map(given) do
    with {:ok, parameters} <- parameters(module) do
      Parameter.validate(parameters, given)
    end
  end

  @doc """
  The component's configured declarations for given settings: the settings validated, then
  `declarations/1` called with every bindable parameter at its default (spec/01 §1.1), and
  its answer built by `Macaw.Component.Declarations.new/2`.
  """
  @spec declarations(module(), map()) :: {:ok, Declarations.t()} | {:error, [fault(), ...]}
  def declarations(module, given) when is_map(given) do
    with {:ok, parameters} <- parameters(module),
         {:ok, settings} <- Parameter.validate(parameters, given) do
      fixed =
        for {name, %{bindable: true, default: default}} <- parameters,
            into: settings,
            do: {name, default}

      case module.declarations(fixed) do
        {:ok, answer} when is_list(answer) or is_map(answer) -> Declarations.new(answer, module)
        {:error, [_ | _] = faults} -> {:error, faults}
        other -> {:error, [{[], {:bad_declarations, other}}]}
      end
    end
  end

  @doc """
  A slot's row budget at a size: `{:ok, nil}` for a component without `budget/3`, else
  `{:ok, rows}` for a positive integer or `nil`, and `{:error, {:bad_budget, answer}}`
  otherwise (spec/01 §1.4).
  """
  @spec budget(module(), String.t(), map(), {number(), number()}) ::
          {:ok, pos_integer() | nil} | {:error, {:bad_budget, term()}}
  def budget(module, slot, settings, {_w, _h} = size) when is_binary(slot) do
    if exported?(module, :budget, 3) do
      case module.budget(slot, settings, size) do
        rows when (is_integer(rows) and rows > 0) or is_nil(rows) -> {:ok, rows}
        other -> {:error, {:bad_budget, other}}
      end
    else
      {:ok, nil}
    end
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
  defp words(reason), do: inspect(reason)

  @doc false
  # Every fault at once, ordered by path, or the value.
  @spec answer([fault()], term()) :: {:ok, term()} | {:error, [fault(), ...]}
  def answer([], value), do: {:ok, value}
  def answer(faults, _value), do: {:error, Enum.sort_by(faults, &elem(&1, 0))}
end
