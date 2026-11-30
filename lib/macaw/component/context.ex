defmodule Macaw.Component.Context do
  @moduledoc """
  The context a component renders in (spec/02 §2): its mode, instance, size, the
  display's pixel ratio, root font size, heading level, theme, the viewer's preferences
  and motion preference, the holder's now, the cell's resolved bindings, each bound
  slot's schema, and the colors the page or design declares for a field's values.

  `ratio` is how many device pixels a CSS pixel holds where the instance is shown, `1`
  until a hook's size report says otherwise; `motion` is `:reduce` when the viewer asks
  for less motion, so a value that eases on the server draws its targets at once.

  The host computes it: on a page the core, elsewhere the adopter. The component never
  knows which, and never reads a clock: `now` is the holder's. `bindings` is
  `%{slot => %{role => field | [field, ...]}}`, each slot's binding as
  `Macaw.Component.Slot.resolve/3` resolves it, so a component reads the field bound to a
  role with `field/3` and never repeats the defaulting rule. `schemas` is
  `%{slot => Macaw.Data.Schema.t()}`, the schema each bound slot's source describes, so a
  component heads a field with its `label/3` and `unit/3`. `link` is the host's link
  builder, set in `:socketless` when the host keeps state in the URL: a component asks it
  for the `href` an event would give with `Macaw.Component.Client.link/3`, never directly.
  `selection` is the selection the host hands the cell, `nil` for none, in the shape a
  contained cell is handed it through `bound/3`: one entry per identity field, in name
  order, `%{fields: [field, ...], value: value}`. A `:pure` component draws it by asking
  `selected?/2` of each row.

      iex> {:ok, ctx} = Macaw.Component.Context.new(mode: :live, instance: "cards-1", size: {640, 400}, now: ~U[2026-10-28 12:00:00Z])
      iex> {Macaw.Component.Context.heading(ctx, 0), Macaw.Component.Context.heading(ctx, 1)}
      {"h2", "h3"}
      iex> Macaw.Component.Context.id(ctx, "item-3")
      "cards-1-item-3"
      iex> {:ok, ctx} = Macaw.Component.Context.new(mode: :live, instance: "chart-1", size: {640, 400}, now: ~U[2026-10-28 12:00:00Z], bindings: %{"points" => %{"x" => "t", "y" => ["in", "out"]}})
      iex> {Macaw.Component.Context.field(ctx, "points", "x"), Macaw.Component.Context.field(ctx, "points", "y"), Macaw.Component.Context.field(ctx, "points", "label")}
      {"t", ["in", "out"], nil}
      iex> {:ok, ctx} = Macaw.Component.Context.new(mode: :live, instance: "map-1", size: {640, 400}, now: ~U[2026-10-28 12:00:00Z], selection: [%{fields: ["station", "site"], value: "s-2"}])
      iex> {Macaw.Component.Context.selected?(ctx, %{"site" => "s-2"}), Macaw.Component.Context.selected?(ctx, %{"station" => "s-1"})}
      {true, false}
  """

  alias Macaw.Component.Mode
  alias Macaw.Data.Format.Locale
  alias Macaw.Data.{Schema, Table}
  alias Macaw.Layers.{Color, Theme}

  @fields [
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
  @required [:mode, :instance, :size, :now]
  @stable [
    :instance,
    :root_font_size,
    :heading_level,
    :theme,
    :preferences,
    :bindings,
    :schemas,
    :colors
  ]
  @motions [:full, :reduce]
  @local ~r/\A[A-Za-z0-9_-]+\z/

  @enforce_keys @required
  defstruct mode: nil,
            instance: nil,
            size: nil,
            measured: false,
            ratio: 1,
            root_font_size: 16,
            heading_level: 2,
            theme: nil,
            preferences: %{
              zone: "Etc/UTC",
              units: :as_posted,
              shortcuts: %{},
              locale: %Locale{}
            },
            motion: :full,
            now: nil,
            bindings: %{},
            schemas: %{},
            link: nil,
            selection: nil,
            colors: %{}

  @typedoc """
  The selection the host hands the cell (spec/02 §2), in the shape a contained cell is
  handed it: `nil` for none, else one entry per field of the identity, in name order, each
  with the cell's fields that are that field through the surface's links and the value.
  """
  @type selection :: nil | [%{fields: [String.t(), ...], value: term()}, ...]

  @typedoc "The viewer's motion preference (spec/02 §2): full motion, or reduced."
  @type motion :: :full | :reduce

  @type t :: %__MODULE__{
          mode: Mode.t(),
          instance: String.t(),
          size: {number(), number()},
          measured: boolean(),
          ratio: number(),
          root_font_size: number(),
          heading_level: 1..6,
          theme: Theme.t(),
          preferences: %{
            zone: String.t(),
            units: atom(),
            shortcuts: map(),
            locale: Locale.t()
          },
          motion: motion(),
          now: DateTime.t(),
          bindings: %{String.t() => %{String.t() => String.t() | [String.t(), ...]}},
          schemas: %{String.t() => Schema.t()},
          link: (Macaw.Component.Client.link_event() -> String.t() | nil) | nil,
          selection: selection(),
          colors: colors()
        }

  @typedoc """
  The page's or design's colors for a field's values (spec/02 §2, #101): `%{field =>
  %{value => color}}`, each field named as the schema spells it and each color a color
  value (`Macaw.Layers.Color`: a literal, or a theme's color or a transform of one).
  """
  @type colors :: %{String.t() => %{term() => term()}}

  @doc "The motion preferences, `:full` then `:reduce` (spec/02 §2)."
  @spec motions() :: [motion(), ...]
  def motions, do: @motions

  @doc "The fields, in the order of spec/02 §2's table."
  @spec fields() :: [atom(), ...]
  def fields, do: @fields

  @doc """
  The fields that hold for a placement's life (spec/02 §1), in `fields/0`'s order: those a
  component's `prepare/2` may read. A host prepares a placement again when one of them
  changes, as when its settings do; the others (`mode`, `size`, `measured`, `ratio`,
  `motion`, `now`, `link`, `selection`) change from render to render.

      iex> Macaw.Component.Context.stable_fields()
      [:instance, :root_font_size, :heading_level, :theme, :preferences, :bindings, :schemas, :colors]
  """
  @spec stable_fields() :: [atom(), ...]
  def stable_fields, do: @stable

  # `seen` once every required field was met.
  @seen_all 0b1111

  @doc """
  A context from a keyword list or a map: `{:ok, context}` or every fault at once, each
  `{[field], reason}`, an unknown field `:unknown_key` and a missing required one
  `:required`. Each given field is judged once, in one pass over what is given, and a
  keyword list that repeats a key is judged by its last value. The theme defaults to
  `Macaw.Layers.Theme.default()`, evaluated only for a context given none. A bad binding
  is a fault at its path under `[:bindings]`: `:not_a_map`, `:bad_name` for a slot or
  role that is not a non-empty string, `:not_a_field` for a field that is neither a
  non-empty string nor a non-empty list of them. A bad `schemas` is a fault under `[:schemas]`:
  `:not_a_map`, `:bad_name` for a slot, `:not_a_schema` for a value that is no
  `%Macaw.Data.Schema{}`. A `link` that is neither `nil` nor a function of one argument is
  `{[:link], :not_a_function}`. A `ratio` that is no positive number is
  `{[:ratio], :not_positive}`, and a `motion` other than `:full` or `:reduce`
  `{[:motion], {:unknown_motion, motion}}`. The `preferences` are `zone`, `units`,
  `shortcuts` and `locale`, the viewer's `%Macaw.Data.Format.Locale{}`: preferences that
  leave `locale` out carry `Macaw.Data.Format.Locale.english()`, and a `locale` that is no
  `Locale` is `{[:preferences, :locale], :not_a_locale}`. A `selection` that is neither
  `nil` nor a non-empty list of maps of exactly `fields`, a non-empty list of non-empty
  strings, and `value`, a scalar (no `nil`, list or plain map), is
  `{[:selection], :not_a_selection}`. `colors`, `%{}` by default, is `%{field => %{value
  => color}}` (#101): a field that is not a non-empty string is `{[:colors, field],
  :bad_name}`, a field's values that are no map `{[:colors, field], :not_a_map}`, and a
  color that is no color value `{[:colors, field, value], :not_a_color}`.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [Macaw.Component.fault(), ...]}
  def new(attrs) when is_list(attrs), do: attrs |> given({blank(), %{}, 0}) |> answer()

  def new(%{} = attrs) when not is_struct(attrs),
    do: :maps.fold(&judge/3, {blank(), %{}, 0}, attrs) |> answer()

  @doc """
  A context from parts a host has already judged (#86): a keyword list or a map of the
  fields, built into the context without judging any of them again. It trusts its caller.
  Every given field must be one `new/1` would keep, the four required fields among them,
  as a host's own validation produced them; this constructor checks none of it. For such
  input it answers the context `new/1` answers, its defaults filled in the same way: the
  theme `Macaw.Layers.Theme.default()` when none is given, and preferences that leave
  `locale` out carrying `Macaw.Data.Format.Locale.english()`.

  Use it where the host builds a context per cell per render from parts it validated
  once, such as a cell's bindings and schemas; anything else goes through `new/1`, which
  judges every field. A field outside `fields/0` is a programming error in the caller.

      iex> attrs = [mode: :live, instance: "chart-1", size: {640, 400}, now: ~U[2026-10-28 12:00:00Z], bindings: %{"points" => %{"x" => "t"}}]
      iex> {:ok, Macaw.Component.Context.validated(attrs)} == Macaw.Component.Context.new(attrs)
      true
  """
  @spec validated(keyword() | map()) :: t()
  def validated(attrs) when is_list(attrs), do: attrs |> trusted(blank()) |> defaulted()

  def validated(%{} = attrs) when not is_struct(attrs),
    do:
      :maps.fold(fn key, value, context -> put(context, key, value) end, blank(), attrs)
      |> defaulted()

  defp trusted([{key, value} | rest], context), do: trusted(rest, put(context, key, value))
  defp trusted([], context), do: context

  defp defaulted(%__MODULE__{theme: nil} = context), do: %{context | theme: Theme.default()}
  defp defaulted(context), do: context

  # One pass over the given fields (#79): each is judged once and put in the context as it
  # is met, with no map of the attributes built first. `faults` holds each faulting field's
  # faults by its key, so a key a keyword list repeats is judged by its last value, the
  # one the context keeps, as before; it stays the empty map while no field faults, a valid
  # context's every call. `seen` has a bit for each required field met, so a required field
  # given as `nil` is judged, not missing. `blank/0` is the context before any field is
  # put in, a literal the compiler builds once.
  defp blank, do: %__MODULE__{mode: nil, instance: nil, size: nil, now: nil}

  defp given([{key, value} | rest], acc), do: given(rest, judge(key, value, acc))
  defp given([], acc), do: acc

  defp judge(key, value, {context, faults, seen}) when key in @fields do
    faults =
      case faults(key, value) do
        [] when faults == %{} -> faults
        [] -> Map.delete(faults, key)
        found -> Map.put(faults, key, found)
      end

    {put(context, key, value), faults, Bitwise.bor(seen, bit(key))}
  end

  defp judge(key, _value, {context, faults, seen}),
    do: {context, Map.put(faults, {:unknown, key}, [{[key], :unknown_key}]), seen}

  defp bit(:mode), do: 0b0001
  defp bit(:instance), do: 0b0010
  defp bit(:size), do: 0b0100
  defp bit(:now), do: 0b1000
  defp bit(_optional), do: 0

  # Preferences without a locale carry English's, the default (spec/02 §2).
  defp put(context, :preferences, %{zone: _, units: _, shortcuts: _} = p)
       when map_size(p) == 3,
       do: %{context | preferences: Map.put(p, :locale, Locale.english())}

  defp put(context, key, value), do: Map.replace!(context, key, value)

  # The theme is Theme.default() only for a valid context given none, so a host that gives
  # one never builds the default (#79). A given theme that is `nil` is a fault, never here.
  defp answer({%__MODULE__{theme: nil} = context, faults, @seen_all}) when faults == %{},
    do: {:ok, %{context | theme: Theme.default()}}

  defp answer({context, faults, @seen_all}) when faults == %{}, do: {:ok, context}

  defp answer({_context, faults, seen}) do
    missing = for key <- @required, Bitwise.band(seen, bit(key)) == 0, do: {[key], :required}
    Macaw.Component.answer(missing ++ Enum.concat(Map.values(faults)), nil)
  end

  defp faults(:bindings, bindings), do: binding_faults(bindings)

  defp faults(:preferences, %{locale: locale} = p) when map_size(p) == 4 do
    shape = faults(:preferences, Map.delete(p, :locale))

    if match?(%Locale{}, locale),
      do: shape,
      else: shape ++ [{[:preferences, :locale], :not_a_locale}]
  end

  defp faults(:schemas, %{} = schemas) when not is_struct(schemas) do
    Enum.flat_map(schemas, fn {slot, schema} ->
      name = if name?(slot), do: [], else: [{[:schemas, slot], :bad_name}]
      name ++ if(match?(%Schema{}, schema), do: [], else: [{[:schemas, slot], :not_a_schema}])
    end)
  end

  defp faults(:schemas, _schemas), do: [{[:schemas], :not_a_map}]

  defp faults(:colors, %{} = colors) when not is_struct(colors) do
    Enum.flat_map(colors, fn
      {field, %{} = values} when not is_struct(values) ->
        name = if name?(field), do: [], else: [{[:colors, field], :bad_name}]

        name ++
          for {value, color} <- values,
              not color?(color),
              do: {[:colors, field, value], :not_a_color}

      {field, _values} ->
        [{[:colors, field], :not_a_map}]
    end)
  end

  defp faults(:colors, _colors), do: [{[:colors], :not_a_map}]

  defp faults(key, value) do
    case fault(key, value) do
      nil -> []
      reason -> [{[key], reason}]
    end
  end

  defp fault(:mode, mode), do: if(mode in Mode.all(), do: nil, else: {:unknown_mode, mode})

  defp fault(:instance, id),
    do: if(is_binary(id) and Regex.match?(@local, id), do: nil, else: :bad_id)

  defp fault(:size, {w, h}) when is_number(w) and is_number(h) and w > 0 and h > 0, do: nil
  defp fault(:size, _size), do: :not_a_size
  defp fault(:ratio, r), do: if(is_number(r) and r > 0, do: nil, else: :not_positive)
  defp fault(:motion, m), do: if(m in @motions, do: nil, else: {:unknown_motion, m})
  defp fault(:measured, m), do: if(is_boolean(m), do: nil, else: :not_a_boolean)

  defp fault(:root_font_size, s),
    do: if(is_number(s) and s > 0, do: nil, else: :not_positive)

  defp fault(:heading_level, l), do: if(l in 1..6, do: nil, else: :not_a_level)
  defp fault(:theme, %Theme{}), do: nil
  defp fault(:theme, _theme), do: :not_a_theme
  defp fault(:now, %DateTime{}), do: nil
  defp fault(:now, _now), do: :not_a_datetime
  defp fault(:link, nil), do: nil
  defp fault(:link, link) when is_function(link, 1), do: nil
  defp fault(:link, _link), do: :not_a_function
  defp fault(:selection, nil), do: nil
  defp fault(:selection, s), do: if(selection?(s), do: nil, else: :not_a_selection)

  defp fault(:preferences, %{zone: zone, units: units, shortcuts: shortcuts} = p)
       when map_size(p) == 3 do
    cond do
      not (is_binary(zone) and zone != "") -> {:zone, zone}
      units not in Macaw.Data.Quantity.systems() -> {:units, units}
      not (is_map(shortcuts) and not is_struct(shortcuts)) -> {:shortcuts, shortcuts}
      true -> nil
    end
  end

  defp fault(:preferences, _p), do: :not_preferences

  defp binding_faults(%{} = bindings) when not is_struct(bindings) do
    Enum.flat_map(bindings, fn {slot, roles} ->
      path = [:bindings, slot]
      name = if name?(slot), do: [], else: [{path, :bad_name}]
      name ++ role_faults(path, roles)
    end)
  end

  defp binding_faults(_bindings), do: [{[:bindings], :not_a_map}]

  defp role_faults(path, %{} = roles) when not is_struct(roles) do
    Enum.flat_map(roles, fn {role, field} ->
      name = if name?(role), do: [], else: [{path ++ [role], :bad_name}]
      name ++ if(field?(field), do: [], else: [{path ++ [role], :not_a_field}])
    end)
  end

  defp role_faults(path, _roles), do: [{path, :not_a_map}]

  defp name?(name), do: is_binary(name) and name != ""

  # A color value a theme reads (macaw_layers 04 §1.3), every theme name it reads one a
  # theme may hold: a literal, or a theme's color or a transform of one. Never a string.
  defp color?(term), do: Color.value?(term) and Enum.all?(color_names(term), &Color.name?/1)

  defp color_names({:color, name}), do: [name]
  defp color_names({:ramp, name, _t}), do: [name]
  defp color_names({:blend, colors}), do: Enum.flat_map(colors, &color_names/1)
  defp color_names({:contrast, c}), do: color_names(c)
  defp color_names({_op, c, _t}), do: color_names(c)
  defp color_names(_literal_or_slot), do: []

  # A selection is a non-empty proper list of entries, each a map of exactly `fields`, a
  # non-empty proper list of names, and `value`, a scalar: no `nil`, list or plain map.
  defp selection?([entry]), do: entry?(entry)
  defp selection?([entry | rest]), do: entry?(entry) and selection?(rest)
  defp selection?(_other), do: false

  defp entry?(%{fields: fields, value: value} = entry) when map_size(entry) == 2,
    do: names?(fields) and scalar?(value)

  defp entry?(_other), do: false

  defp names?([name]), do: name?(name)
  defp names?([name | rest]), do: name?(name) and names?(rest)
  defp names?(_other), do: false

  defp scalar?(value) when is_nil(value) or is_list(value), do: false
  defp scalar?(value) when is_map(value), do: is_struct(value)
  defp scalar?(_value), do: true
  defp field?([_ | _] = fields), do: Enum.all?(fields, &name?/1)
  defp field?(field), do: name?(field)

  @doc """
  The heading element `depth` levels below the component's top (`0` for its top):
  `"h<level + depth>"`, never past `"h6"`.
  """
  @spec heading(t(), non_neg_integer()) :: String.t()
  def heading(%__MODULE__{heading_level: level}, depth) when is_integer(depth) and depth >= 0,
    do: "h#{min(level + depth, 6)}"

  @doc """
  The field bound to `role` of `slot`: a string for a one-field role, the list of fields
  for a `many` role, `nil` for a slot or role the context does not bind.
  """
  @spec field(t(), String.t(), String.t()) :: String.t() | [String.t(), ...] | nil
  def field(%__MODULE__{bindings: bindings}, slot, role),
    do: bindings |> Map.get(slot, %{}) |> Map.get(role)

  @doc """
  The words that head `field` of `slot`: its schema's `label`, else the field's name, so a
  header never needs the schema to exist.
  """
  @spec label(t(), String.t(), String.t()) :: String.t()
  def label(%__MODULE__{} = context, slot, field) when is_binary(field) do
    case attribute(context, slot, field, :label) do
      {:ok, label} -> label
      :error -> field
    end
  end

  @doc "The unit `field` of `slot` is posted in, its schema's UCUM `unit`, or `nil` for none."
  @spec unit(t(), String.t(), String.t()) :: String.t() | nil
  def unit(%__MODULE__{} = context, slot, field) when is_binary(field) do
    case attribute(context, slot, field, :unit) do
      {:ok, unit} -> unit
      :error -> nil
    end
  end

  defp attribute(%__MODULE__{schemas: schemas}, slot, field, key) do
    case Map.fetch(schemas, slot) do
      {:ok, schema} -> Schema.fetch(schema, field, key)
      :error -> :error
    end
  end

  @doc """
  Whether `row` holds the selection the context carries (spec/02 §2): for every entry, one
  of its fields holds the entry's value (`==`), so a composite identity needs every entry
  to match and a linked field matches as its canonical one does. A row is a map read by
  either spelling of a field's name, as `Macaw.Data.Table.get/2` reads one. With no
  selection, no row holds it.
  """
  @spec selected?(t(), map()) :: boolean()
  def selected?(%__MODULE__{selection: nil}, row) when is_map(row), do: false

  def selected?(%__MODULE__{selection: entries}, row) when is_map(row),
    do: Enum.all?(entries, fn %{fields: fields, value: value} -> held?(row, fields, value) end)

  defp held?(row, [field | rest], value),
    do: Table.get(row, field) == value or held?(row, rest, value)

  defp held?(_row, [], _value), do: false

  @doc """
  The color the page or design declares for `value` of `field` (spec/02 §2, #101):
  `{:ok, color}`, or `:error` when it declares none. The field is read by either spelling
  of its name, and a value by the term it is, an atom also by its spelling, as a table
  reads a category back as its string.

  Precedence is the reader's: a component colors a value by this mapping first, then by
  the value's `status` role, then by its position in the series.

      iex> {:ok, ctx} = Macaw.Component.Context.new(mode: :live, instance: "c", size: {1, 1}, now: ~U[2026-10-28 12:00:00Z], colors: %{"platform" => %{"ios" => {:color, "info"}}})
      iex> {Macaw.Component.Context.color(ctx, :platform, :ios), Macaw.Component.Context.color(ctx, "platform", "web")}
      {{:ok, {:color, "info"}}, :error}
  """
  @spec color(t(), String.t() | atom(), term()) :: {:ok, term()} | :error
  def color(%__MODULE__{colors: colors}, field, value) do
    with {:ok, values} <- Map.fetch(colors, spelled(field)) do
      case Map.fetch(values, value) do
        {:ok, color} ->
          {:ok, color}

        :error when is_atom(value) and value not in [nil, true, false] ->
          Map.fetch(values, Atom.to_string(value))

        :error ->
          :error
      end
    end
  end

  defp spelled(field) when is_atom(field) and field not in [nil, true, false],
    do: Atom.to_string(field)

  defp spelled(field), do: field

  @doc """
  An element id unique to the instance, `"<instance>-<local>"`, stable across renders.
  `local` is a non-empty string of letters, digits, `-` and `_`; anything else raises
  `ArgumentError`, a programming error in the component.
  """
  @spec id(t(), String.t()) :: String.t()
  def id(%__MODULE__{instance: instance}, local) do
    (is_binary(local) and Regex.match?(@local, local)) ||
      raise ArgumentError, "an id's local part is letters, digits, - and _, got #{inspect(local)}"

    instance <> "-" <> local
  end
end
