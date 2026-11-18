defmodule Macaw.Component.Client do
  @moduledoc """
  The client protocols every adopter shares (spec/02 §8): the announcer's two regions, the
  announce event, the client bus, the event wire (§8.3), and a hook's requests and size
  reports (§8.5). Each is found, not created per component, so components share one
  announcer and one bus on any page.

  The package ships a module implementing both for hooks, `module_path/0`, which a host
  serves and a hook imports at `module_url/0`. What a component declares reaches it as the
  data attributes `attributes/1` renders.
  """

  alias Macaw.Component.{Context, Declarations, Mode}
  alias Macaw.Layers.Color

  @doc "The announcer's region ids."
  @spec announcer_ids() :: %{polite: String.t(), assertive: String.t()}
  def announcer_ids, do: %{polite: "mw-announcer-polite", assertive: "mw-announcer-assertive"}

  @doc "The DOM event a hook dispatches to request an announcement."
  @spec announce_event() :: String.t()
  def announce_event, do: "macaw:announce"

  @doc "The property of `window` the client bus lives under."
  @spec bus_name() :: String.t()
  def bus_name, do: "MacawBus"

  @doc "The attribute carrying the announcement names a component declares (`announces`)."
  @spec announces_attribute() :: String.t()
  def announces_attribute, do: "data-mw-announces"

  @doc "The attribute carrying the bus keys a component declares (`local`)."
  @spec local_attribute() :: String.t()
  def local_attribute, do: "data-mw-local"

  @doc "The attribute carrying the instance id of a component's element, for `emit`."
  @spec instance_attribute() :: String.t()
  def instance_attribute, do: "data-mw-instance"

  @doc "The attribute carrying the event names a component declares (`events`)."
  @spec events_attribute() :: String.t()
  def events_attribute, do: "data-mw-events"

  @doc "The attribute carrying the request names a component declares (`requests`)."
  @spec requests_attribute() :: String.t()
  def requests_attribute, do: "data-mw-requests"

  @doc """
  The LiveView event a hook asks its contained value through (spec/02 §8.5), its params
  `%{"instance" => id, "name" => name, "payload" => payload}`.
  """
  @spec request_event() :: String.t()
  def request_event, do: "mw-request"

  @doc """
  The event a host pushes a request's answer to the page as (spec/02 §8.5), its payload
  `%{instance: id, name: name, answer: answer}`.
  """
  @spec answer_event() :: String.t()
  def answer_event, do: "mw:answer"

  @doc """
  The DOM event a hook dispatches to report its instance's measured size (spec/02 §8.5),
  bubbling, with detail `{width, height, ratio}`.
  """
  @spec size_event() :: String.t()
  def size_event, do: "macaw:size"

  @doc "The shared client module's file in this package, relative to its root."
  @spec module_path() :: String.t()
  def module_path, do: "priv/static/macaw_component/client.js"

  @doc """
  The same-origin path a hook imports the shared module from, where a host serves
  `priv/static` with `Plug.Static, at: "/", from: {:macaw_component, "priv/static"}`.
  """
  @spec module_url() :: String.t()
  def module_url, do: "/macaw_component/client.js"

  @doc """
  The data attributes that hand a component's declared announcement names and bus keys to
  the client: `announces` in declared order and `local`'s keys sorted, each a JSON list.
  A component puts them on the element its hook is attached to, or an ancestor of it
  within the component, for example `<div phx-hook="Cards" {Client.attributes(@declarations)}>`.
  Both are always present, so a component that declares nothing has nothing accepted.

      iex> {:ok, d} = Macaw.Component.Declarations.new([announces: ["matches"], local: %{"hover" => :time}], nil)
      iex> Macaw.Component.Client.attributes(d)
      [{"data-mw-announces", ~s(["matches"])}, {"data-mw-local", ~s(["hover"])}]
  """
  @spec attributes(Declarations.t()) :: [{String.t(), String.t()}, ...]
  def attributes(%Declarations{announces: announces, local: local}) do
    [
      {announces_attribute(), JSON.encode!(announces)},
      {local_attribute(), JSON.encode!(local |> Map.keys() |> Enum.sort())}
    ]
  end

  @doc """
  The data attributes a component's hook reads (spec/02 §8.1): `attributes/1`'s two, then
  the context's instance as `data-mw-instance`, the declared `events`, in declared order,
  as a JSON list in `data-mw-events`, and the declared `requests`, in declared order, as a
  JSON list in `data-mw-requests`. The client module's `emit` reads the instance and the
  events to send an event its hook works out in the browser (§8.2), and its `request` and
  `onAnswer` the instance and the requests (§8.5).

      iex> {:ok, d} = Macaw.Component.Declarations.new([events: ["brush"]], nil)
      iex> attrs = [instance: "status-chart", size: {640, 400}, now: ~U[2026-11-10 12:00:00Z]]
      iex> {:ok, context} = Macaw.Component.Context.new([mode: :live] ++ attrs)
      iex> Macaw.Component.Client.attributes(d, context)
      [{"data-mw-announces", "[]"}, {"data-mw-local", "[]"}, {"data-mw-instance", "status-chart"}, {"data-mw-events", ~s(["brush"])}, {"data-mw-requests", "[]"}]
  """
  @spec attributes(Declarations.t(), Context.t()) :: [{String.t(), String.t()}, ...]
  def attributes(
        %Declarations{events: events, requests: requests} = declarations,
        %Context{instance: instance}
      ) do
    attributes(declarations) ++
      [
        {instance_attribute(), instance},
        {events_attribute(), JSON.encode!(events)},
        {requests_attribute(), JSON.encode!(requests)}
      ]
  end

  @doc "The one LiveView event every component's events arrive as (spec/02 §8.3)."
  @spec event_name() :: String.t()
  def event_name, do: "mw-event"

  @doc "The attribute holding an event's JSON payload (spec/02 §8.3)."
  @spec event_attribute() :: String.t()
  def event_attribute, do: "phx-value-mw"

  @doc """
  The attributes that make an element emit an event (spec/02 §8.3), for HEEx to splice
  into its tag: `<button type="button" {Client.event(@context, "sort", value: "p50")}>`.

  In `:live` and `:socketless`, `phx-click` is `event_name/0` and `event_attribute/0` holds
  the event as JSON, the context's instance, the name, and `value:` and `identity:` when
  given; in `:neutral` and `:print`, nothing.

  This is the wire's outbound edge: a component hands it the terms it holds, and it
  encodes them. `value` is a string, a number, a boolean, `nil`, a `DateTime`, a point
  `{lon, lat}`, a literal `Macaw.Layers.Color`, or a list or string-keyed map of these;
  `identity` a string-keyed map of strings, numbers, booleans, `nil` and `DateTime`s. A
  `DateTime` is written as its ISO 8601 spelling in UTC, shifted there if it is in another
  zone; a point as the list `[lon, lat]`; a color as its CSS hex (`Color.to_css/1`);
  everything else as JSON has it. Anything else is a wrong call.

      iex> attrs = [instance: "status-table", size: {640, 400}, now: ~U[2026-11-10 12:00:00Z]]
      iex> {:ok, context} = Macaw.Component.Context.new([mode: :live] ++ attrs)
      iex> Macaw.Component.Client.event(context, "sort", value: %{"sort" => "p50", "order" => "desc"})
      [{"phx-click", "mw-event"}, {"phx-value-mw", ~s({"instance":"status-table","name":"sort","value":{"order":"desc","sort":"p50"}})}]
      iex> Macaw.Component.Client.event(context, "select", identity: %{"t" => ~U[2026-11-10 11:00:00Z]})
      [{"phx-click", "mw-event"}, {"phx-value-mw", ~s({"identity":{"t":"2026-11-10T11:00:00Z"},"instance":"status-table","name":"select"})}]
      iex> {:ok, print} = Macaw.Component.Context.new([mode: :print] ++ attrs)
      iex> Macaw.Component.Client.event(print, "sort", value: "p50")
      []
  """
  @spec event(Context.t(), String.t(), keyword()) :: [{String.t(), String.t()}]
  def event(%Context{mode: mode, instance: instance}, name, opts \\ [])
      when is_binary(name) and name != "" and is_list(opts) do
    opts = Keyword.validate!(opts, [:value, :identity])
    payload = %{"instance" => instance, "name" => name}

    payload =
      payload
      |> put_given(opts, :value, &data/1)
      |> put_given(opts, :identity, &identity/1)

    if Mode.allows?(mode, :events),
      do: [{"phx-click", event_name()}, {event_attribute(), JSON.encode!(payload)}],
      else: []
  end

  @typedoc """
  One render's builder of one event's attributes for many rows (spec/02 §8.3), from
  `events/2`: the payload's fixed part, encoded and escaped once. Hand it to `row_event/2`.
  """
  @opaque events :: {:mw_events, iodata()} | :mw_inert

  @doc """
  A builder of `name`'s attributes for many rows of one render (spec/02 §8.3), for a
  component that makes every row of a table or a list emit the same event with its own
  `value:` and `identity:`. The instance and the name are the same for every row, so they
  are encoded and HTML-escaped here, once; `row_event/2` encodes each row's own part.

  It takes the context and the name as `event/3` does, and an empty or non-string name is
  the same wrong call. In `:neutral` and `:print` it is inert, and every row's attributes
  are empty.
  """
  @spec events(Context.t(), String.t()) :: events()
  def events(%Context{mode: mode, instance: instance}, name)
      when is_binary(name) and name != "" do
    if Mode.allows?(mode, :events) do
      fixed = ~s("instance":) <> JSON.encode!(instance) <> ~s(,"name":) <> JSON.encode!(name)
      {:mw_events, Phoenix.HTML.Engine.html_escape(fixed)}
    else
      :mw_inert
    end
  end

  # The rendered attributes' fixed text around the payload, escaped as
  # Phoenix.HTML.attributes_escape/1 escapes event/3's pairs.
  @head ~s( phx-click="mw-event" phx-value-mw="{)
  @identity "&quot;identity&quot;:"
  @value ",&quot;value&quot;:"

  @doc """
  One row's event attributes from `events/2`'s builder (spec/02 §8.3), rendered as iodata
  to splice into a tag that a component builds as iodata: `["<button type=\\"button\\"",
  Client.row_event(events, value: v, identity: id), ">"]`.

  The bytes are those of `event/3`'s attributes for the same context, name, value and
  identity once rendered with `Phoenix.HTML.attributes_escape/1`: a space, `phx-click`
  and `phx-value-mw` holding the payload as escaped JSON, the same JSON. `value:` and
  `identity:` are as `event/3` takes them and are written by the same encoding rule; each
  may be left out, and they may come in either order. Another option or a value outside
  the rule is the same wrong call as for `event/3`. An inert builder answers `[]` for
  every row without encoding it.

  Per row it builds no payload map and no attribute list, and validates no options: the
  row's value and identity are encoded with `JSON.encode_to_iodata!/2` and escaped, and
  the rest was built once by `events/2`. A `row_scalar/1` token, as `value:` or as a value
  of `identity:`, is spliced as the bytes it holds. In HEEx, where markup is safe data,
  use `event/3`.

      iex> attrs = [instance: "status-table", size: {640, 400}, now: ~U[2026-11-10 12:00:00Z]]
      iex> {:ok, context} = Macaw.Component.Context.new([mode: :live] ++ attrs)
      iex> events = Macaw.Component.Client.events(context, "select")
      iex> events |> Macaw.Component.Client.row_event(value: "a<b", identity: %{"host" => "a<b"}) |> IO.iodata_to_binary()
      ~s( phx-click="mw-event" phx-value-mw="{&quot;identity&quot;:{&quot;host&quot;:&quot;a&lt;b&quot;},&quot;instance&quot;:&quot;status-table&quot;,&quot;name&quot;:&quot;select&quot;,&quot;value&quot;:&quot;a&lt;b&quot;}")
      iex> {:ok, print} = Macaw.Component.Context.new([mode: :print] ++ attrs)
      iex> print |> Macaw.Component.Client.events("select") |> Macaw.Component.Client.row_event(value: "a")
      []
  """
  @spec row_event(events(), keyword()) :: iodata()
  def row_event({:mw_events, fixed}, value: value, identity: identity),
    do: [@head, @identity, row_identity(identity), ?,, fixed, @value, row_value(value), "}\""]

  def row_event({:mw_events, fixed}, identity: identity, value: value),
    do: [@head, @identity, row_identity(identity), ?,, fixed, @value, row_value(value), "}\""]

  def row_event({:mw_events, fixed}, value: value),
    do: [@head, fixed, @value, row_value(value), "}\""]

  def row_event({:mw_events, fixed}, identity: identity),
    do: [@head, @identity, row_identity(identity), ?,, fixed, "}\""]

  def row_event({:mw_events, fixed}, []), do: [@head, fixed, "}\""]

  def row_event(:mw_inert, opts) when is_list(opts), do: []

  @typedoc """
  A row's scalar, encoded and escaped once by `row_scalar/1`, for `row_event/2` to splice
  wherever it takes that scalar (spec/02 §8.3).
  """
  @opaque row_scalar :: {:mw_scalar, iodata()}

  @doc """
  A scalar a row writes more than once, encoded once (spec/02 §8.3): for a component that
  makes a row's value its identity, as a table does (`value: v, identity: %{field => v}`).

  `scalar` is what an identity's value may be, a string, a number, a boolean, `nil` or a
  `DateTime`, and is written by the same encoding rule as `row_event/2` writes it, then
  HTML-escaped. The token is opaque. `row_event/2` takes it as `value:` and as a value of
  the `identity:` map, and splices its bytes in place of encoding the term, so a row's
  attributes are the bytes the term itself renders to. Anything else is the same wrong
  call as an identity value `row_event/2` refuses, a `FunctionClauseError`, and so is a
  token anywhere else: nested in a value, or given to `event/3`.

  An inert builder answers `[]` whatever it is given, so in `:neutral` and `:print` a
  component may skip the call, or make it and pay once.

      iex> attrs = [instance: "status-table", size: {640, 400}, now: ~U[2026-11-10 12:00:00Z]]
      iex> {:ok, context} = Macaw.Component.Context.new([mode: :live] ++ attrs)
      iex> events = Macaw.Component.Client.events(context, "select")
      iex> t = Macaw.Component.Client.row_scalar(~U[2026-11-10 11:00:00Z])
      iex> events |> Macaw.Component.Client.row_event(value: t, identity: %{"t" => t}) |> IO.iodata_to_binary()
      ~s( phx-click="mw-event" phx-value-mw="{&quot;identity&quot;:{&quot;t&quot;:&quot;2026-11-10T11:00:00Z&quot;},&quot;instance&quot;:&quot;status-table&quot;,&quot;name&quot;:&quot;select&quot;,&quot;value&quot;:&quot;2026-11-10T11:00:00Z&quot;}")
  """
  @spec row_scalar(String.t() | number() | boolean() | nil | DateTime.t()) :: row_scalar()
  def row_scalar(scalar),
    do: {:mw_scalar, scalar |> JSON.encode_to_iodata!(&scalar/2) |> escape()}

  # A row's value and identity as escaped JSON, encoded by the rule data/1 and identity/1
  # state, but written straight from the terms given: the encoders below are handed each
  # term the encoder meets, so no map or list is rebuilt to be encoded.

  # A row_scalar/1 token is spliced as the bytes it holds, wherever it stands.
  defp row_value({:mw_scalar, bytes}), do: bytes
  defp row_value(value), do: value |> JSON.encode_to_iodata!(&data/2) |> escape()

  # An identity is written as JSON writes a map, pair by pair in the map's own order, so
  # a token's escaped bytes stand in the escaped JSON in place of its term's. Escaping
  # is per character, so the pieces escaped apart are the whole escaped at once.
  defp row_identity(%{} = identity) when not is_struct(identity) do
    case :maps.next(:maps.iterator(identity)) do
      :none -> "{}"
      {key, value, rest} -> [?{, row_pair(key, value) | row_pairs(rest)]
    end
  end

  defp row_pairs(iterator) do
    case :maps.next(iterator) do
      :none -> "}"
      {key, value, rest} -> [?,, row_pair(key, value) | row_pairs(rest)]
    end
  end

  defp row_pair(key, value) when is_binary(key),
    do: [key |> :json.encode_binary() |> escape(), ?: | row_scalar_bytes(value)]

  defp row_scalar_bytes({:mw_scalar, bytes}), do: bytes
  defp row_scalar_bytes(value), do: value |> JSON.encode_to_iodata!(&scalar/2) |> escape()

  defp escape(json), do: json |> IO.iodata_to_binary() |> Phoenix.HTML.Engine.html_escape()

  defp data(%DateTime{} = time, encoder), do: JSON.protocol_encode(time(time), encoder)
  defp data(%Color{} = color, encoder), do: JSON.protocol_encode(Color.to_css(color), encoder)

  defp data({lon, lat}, encoder) when is_number(lon) and is_number(lat),
    do: JSON.protocol_encode([lon, lat], encoder)

  defp data(value, encoder)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value) or
              is_list(value),
       do: JSON.protocol_encode(value, encoder)

  defp data(%{} = map, encoder) when not is_struct(map),
    do: map |> string_keys!() |> JSON.protocol_encode(encoder)

  defp scalar(%DateTime{} = time, encoder), do: JSON.protocol_encode(time(time), encoder)

  defp scalar(value, encoder)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value),
       do: JSON.protocol_encode(value, encoder)

  # A map's keys are strings, or no clause: the wire's contract, as data/1 and identity/1
  # match it.
  defp string_keys!(map),
    do: :maps.fold(fn key, _value, map when is_binary(key) -> map end, map, map)

  @typedoc "What a context's link builder is handed (spec/02 §8.4): the event, as terms."
  @type link_event :: %{instance: String.t(), name: String.t(), value: term(), identity: term()}

  @doc """
  The `href` an event would give (spec/02 §8.4), for a control that works with no socket:
  in `:socketless`, what the context's link builder answers for the event, the context's
  instance, the name, and `value:` and `identity:` as `event/3` takes them; `nil` in every
  other mode, and with no builder. A component that has one renders the control as
  `<a href>`, carrying no event wire; with `nil` it renders the control `event/3` makes.

  Only `:socketless` links: once the socket connects the page renders `:live`, where the
  control is the button again, so a link is the first render's and a socketless visit's
  alone. It carries no `phx-click`, since LiveView would both push the event and follow a
  real `href`. A builder answering anything but a string or `nil` is a wrong call.

      iex> attrs = [instance: "status-table", size: {640, 400}, now: ~U[2026-11-10 12:00:00Z]]
      iex> link = fn %{name: name, value: %{"sort" => sort}} -> "/status?" <> name <> "=" <> sort end
      iex> {:ok, socketless} = Macaw.Component.Context.new([mode: :socketless, link: link] ++ attrs)
      iex> Macaw.Component.Client.link(socketless, "sort", value: %{"sort" => "p50"})
      "/status?sort=p50"
      iex> {:ok, live} = Macaw.Component.Context.new([mode: :live, link: link] ++ attrs)
      iex> Macaw.Component.Client.link(live, "sort", value: %{"sort" => "p50"})
      nil
  """
  @spec link(Context.t(), String.t(), keyword()) :: String.t() | nil
  def link(%Context{} = context, name, opts \\ [])
      when is_binary(name) and name != "" and is_list(opts) do
    opts = Keyword.validate!(opts, [:value, :identity])

    case context do
      %Context{mode: :socketless, link: link} when is_function(link, 1) ->
        event = %{
          instance: context.instance,
          name: name,
          value: Keyword.get(opts, :value),
          identity: Keyword.get(opts, :identity)
        }

        href!(link.(event))

      _no_link ->
        nil
    end
  end

  defp href!(href) when is_binary(href) or is_nil(href), do: href

  defp put_given(payload, opts, key, judge) do
    case Keyword.fetch(opts, key) do
      {:ok, value} -> Map.put(payload, Atom.to_string(key), judge.(value))
      :error -> payload
    end
  end

  # JSON data, a time as its UTC ISO 8601 spelling, a point as [lon, lat], a literal color
  # as its CSS hex, or no clause: the function's contract (spec/00 §4).
  defp data(%DateTime{} = time), do: time(time)
  defp data(%Color{} = color), do: Color.to_css(color)
  defp data({lon, lat}) when is_number(lon) and is_number(lat), do: [lon, lat]

  defp data(value)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value),
       do: value

  defp data(list) when is_list(list), do: Enum.map(list, &data/1)

  defp data(%{} = map) when not is_struct(map),
    do: Map.new(map, fn {key, value} when is_binary(key) -> {key, data(value)} end)

  defp identity(%{} = map) when not is_struct(map),
    do: Map.new(map, fn {key, value} when is_binary(key) -> {key, scalar(value)} end)

  defp scalar(%DateTime{} = time), do: time(time)

  defp scalar(value)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value),
       do: value

  defp time(time), do: time |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_iso8601()
end
