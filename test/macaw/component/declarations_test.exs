defmodule Macaw.Component.DeclarationsTest do
  # Configured declarations (spec/01 §1.2, §1.6–§1.9).
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Component.{Announcement, Declarations, Proxy, Stylesheet}
  alias Macaw.Component.Test.{Broken, Honest, Scene, Uncontained}

  doctest Declarations
  doctest Announcement
  doctest Stylesheet
  doctest Proxy

  defp new(answer), do: Declarations.new(answer, nil)

  @tag verifies: "declares-defaults"
  test "an empty answer builds every default; keyword lists and maps agree" do
    assert Declarations.keys() == [
             :slots,
             :writes,
             :local,
             :events,
             :actions,
             :announces,
             :requests,
             :observes,
             :shortcuts,
             :reading,
             :words,
             :stylesheets,
             :proxy_routes,
             :isolation,
             :access
           ]

    assert {:ok, d} = new([])

    assert Map.from_struct(d) == %{
             slots: %{},
             writes: %{},
             local: %{},
             events: [],
             actions: [],
             announces: [],
             requests: [],
             observes: [],
             shortcuts: [],
             reading: :glance,
             words: nil,
             stylesheets: [],
             proxy_routes: [],
             isolation: :pure,
             access: nil
           }

    answer = [events: ["a"], reading: :read, words: 120, local: %{"hover" => :time}]
    assert new(answer) == new(Map.new(answer))
  end

  @tag verifies: "declares-faults"
  test "every bad key is a fault at its path, every one at once, ordered by path" do
    assert {:error, faults} =
             new(%{
               tint: 1,
               slots: %{"" => %{requires: %{}}},
               writes: %{"zoom" => :number},
               local: %{"hover" => :pixels},
               events: ["a", "", "a"],
               announces: :none,
               observes: ["view", :peek],
               shortcuts: [%{key: "g"}],
               reading: :skim,
               words: -1,
               stylesheets: [7],
               proxy_routes: [%{name: "t", url: "http://x", types: []}],
               isolation: :shared,
               access: ""
             })

    expected = [
      {[:access], :bad_name},
      {[:announces], {:not_a_list, :none}},
      {[:tint], :unknown_key},
      {[:events], {:duplicate, "a"}},
      {[:events, 1], :bad_name},
      {[:isolation], {:unknown_isolation, :shared}},
      {[:local, "hover"], {:not_a_domain_type, :pixels}},
      {[:observes, 1], {:unknown_observation, :peek}},
      {[:proxy_routes, 0, :url], :not_https},
      {[:proxy_routes, 0, :types], :bad_types},
      {[:reading], {:unknown_reading, :skim}},
      {[:shortcuts, 0, :action], :required},
      {[:shortcuts, 0, :description], :required},
      {[:slots, ""], :bad_name},
      {[:stylesheets, 0], :not_a_string},
      {[:words], :not_a_count},
      {[:writes, "zoom"], {:not_standard, "zoom"}}
    ]

    assert Enum.sort(faults) == Enum.sort(expected)
    assert faults == Enum.sort_by(faults, &elem(&1, 0))
    assert new([:not_a_pair]) == {:error, [{[], {:not_a_keyword_list, [:not_a_pair]}}]}
    assert new("x") == {:error, [{[], {:not_a_map, "x"}}]}
  end

  @tag verifies: "declares-faults"
  test "no atom is made from a name" do
    name = "never_an_atom_#{System.unique_integer([:positive])}"
    assert {:ok, _} = new(events: [name], slots: %{name => %{}}, local: %{name => :time})
    assert {:error, _} = new(observes: [name])
    assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
  end

  @tag verifies: "events-actions"
  test "default actions: names as strings, kept in order, every fault at its path at once" do
    actions = [
      %{on: :sort, set: "emphasis", value: {:event, [:value, "sort"]}},
      %{on: "sort", set: :emphasis, value: {:event, :identity}}
    ]

    assert {:ok, d} = Declarations.new([events: ["sort"], actions: actions], Honest.Prose)

    assert d.actions == [
             %{on: "sort", set: "emphasis", value: {:event, [:value, "sort"]}},
             %{on: "sort", set: "emphasis", value: {:event, :identity}}
           ]

    assert {:ok, %{actions: []}} = new([])

    assert {:error, faults} =
             Declarations.new(
               [
                 events: ["sort"],
                 actions: [
                   %{on: "ghost", set: "nope", value: {:event, :time}},
                   %{on: "sort", set: "flaw", value: {:event, [:row, ""]}, also: 1},
                   %{set: "mood"},
                   "sort"
                 ]
               ],
               Broken
             )

    assert faults == [
             {[:actions, 0, :on], {:undeclared, "ghost"}},
             {[:actions, 0, :set], {:unknown_param, "nope"}},
             {[:actions, 0, :value], {:not_an_event_path, {:event, :time}}},
             {[:actions, 1, :also], :unknown_key},
             {[:actions, 1, :set], {:not_bindable, "flaw"}},
             {[:actions, 1, :value], {:not_an_event_path, {:event, [:row, ""]}}},
             {[:actions, 2, :on], :required},
             {[:actions, 2, :value], :required},
             {[:actions, 3], {:not_a_map, "sort"}}
           ]

    assert {:error, [{[:actions], {:not_a_list, %{}}}]} = new(actions: %{})

    # With no module, the parameters aren't checked, as for isolation.
    assert {:ok, _} =
             new(events: ["sort"], actions: [%{on: "sort", set: "x", value: {:event, :value}}])

    assert Declarations.event_paths() == [
             {:event, :value},
             {:event, [:value, "key"]},
             {:event, :identity},
             {:event, [:identity, "field"]},
             {:event, [:row, "field"]}
           ]

    assert Enum.all?(Declarations.event_paths(), &Declarations.event_path?/1)
    refute Declarations.event_path?({:event, [:value, :sort]})
  end

  @tag verifies: "events-unique"
  test "event names are unique, emits?/2 answers declared names, and announcements need one" do
    assert {:error, [{[:events], {:duplicate, "brush"}}]} =
             new(events: ["brush", "pick", "brush"])

    {:ok, d} = new(events: ["brush", "pick"], announces: ["readout"])
    assert Declarations.emits?(d, "brush")
    refute Declarations.emits?(d, "select")

    assert {:ok, %{politeness: :assertive}} =
             Announcement.new(d, %{name: "readout", text: "3 of 9", politeness: :assertive})

    assert {:error, faults} =
             Announcement.new(d, name: "other", text: " ", politeness: :loud, x: 1)

    assert faults == [
             {[:name], {:undeclared, "other"}},
             {[:politeness], {:politeness, :loud}},
             {[:text], :empty},
             {[:x], :unknown_key}
           ]
  end

  @tag verifies: "events-observation-shortcuts"
  test "observes takes the vocabulary by atom or spelling; shortcuts need a key, action and description" do
    assert Component.observations() ==
             [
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

    assert {:ok, %{observes: [:view, :brush]}} = new(observes: ["view", :brush, "view"])

    good = [
      %{key: "?", action: "help", description: "Show shortcuts"},
      %{key: "ArrowUp", action: "up", description: "Move up"}
    ]

    assert {:ok, %{shortcuts: ^good}} = new(shortcuts: good)

    assert {:error, faults} =
             new(
               shortcuts: [
                 %{key: "gg", action: "a", description: "b"},
                 %{key: "k", action: "a", description: "b", extra: 1},
                 %{key: "k", action: "c", description: "d"},
                 :help
               ]
             )

    assert {[:shortcuts, 0, :key], :required} in faults
    assert {[:shortcuts, 1, :extra], :unknown_key} in faults
    assert {[:shortcuts], {:duplicate_key, "k"}} in faults
    assert {[:shortcuts, 3], {:not_a_map, :help}} in faults
  end

  @tag verifies: "client-observation-shape"
  test "observes takes each observation by atom or spelling; its event name is its spelling, beside an event of that name" do
    vocabulary = Component.observations()
    spellings = Enum.map(vocabulary, &Atom.to_string/1)

    assert spellings == [
             "view",
             "dwell",
             "hover_item",
             "focus_item",
             "activate",
             "select",
             "brush",
             "copy",
             "scroll_into_view"
           ]

    assert {:ok, %{observes: ^vocabulary}} = new(observes: vocabulary)
    assert {:ok, %{observes: ^vocabulary}} = new(observes: spellings)

    assert {:ok, %{observes: [:scroll_into_view, :hover_item, :view]}} =
             new(observes: ["scroll_into_view", :hover_item, "hover_item", :view])

    assert {:error, faults} = new(observes: [:view, "peek", :hover, 7])

    assert faults == [
             {[:observes, 1], {:unknown_observation, "peek"}},
             {[:observes, 2], {:unknown_observation, :hover}},
             {[:observes, 3], {:unknown_observation, 7}}
           ]

    assert {:error, [{[:observes], {:not_a_list, "view"}}]} = new(observes: "view")

    assert {:ok, %{events: ["select", "view"], observes: [:select, :view]}} =
             new(events: ["select", "view"], observes: [:select, "view"])
  end

  @tag verifies: "reading-load"
  test "reading is one of three, glance by default; words only with read" do
    assert {:ok, %{reading: :glance}} = new([])
    for r <- [:glance, :scan, :read], do: assert({:ok, %{reading: ^r}} = new(reading: r))
    assert {:ok, %{words: 300}} = new(reading: :read, words: 300)
    assert {:error, [{[:words], :words_without_read}]} = new(reading: :scan, words: 300)
    assert {:error, [{[:words], :not_a_count}]} = new(reading: :read, words: 1.5)
  end

  @tag verifies: "assets-configured"
  test "a stylesheet's path is its digest; another origin is refused; proxy routes are checked" do
    css = ".mw-fade{transition:opacity 200ms}"
    assert Stylesheet.path(css) == Stylesheet.path(css)
    assert Stylesheet.path(css) != Stylesheet.path(css <> " ")
    assert Stylesheet.path(css) =~ ~r"\A/assets/[0-9a-f]{64}\.css\z"

    assert {:ok, _} =
             new(
               stylesheets: [
                 css,
                 ~s|.a{background:url("/i.png")}|,
                 ".b{mask:url(data:image/svg+xml,x)}"
               ]
             )

    for bad <- [
          ~s|@import "https://cdn.example/x.css";|,
          ~s|@import url(//cdn.example/x.css);|,
          ~s|.a{background:url(https://cdn.example/i.png)}|
        ] do
      assert {:error, [{[:stylesheets, 0], :origin}]} = new(stylesheets: [bad])
    end

    route = %{name: "tiles", url: "https://tiles.example/{z}/{x}/{y}.png", types: ["image/png"]}
    assert {:ok, %{proxy_routes: [^route]}} = new(proxy_routes: [route])

    assert {:error, [{[:proxy_routes], {:duplicate, "tiles"}}]} =
             new(proxy_routes: [route, route])

    assert Proxy.placeholders(route) == ["z", "x", "y"]
    assert Proxy.path("geo.map", route, %{"z" => "1"}) == {:error, {:placeholders, ["x", "y"]}}

    assert {:ok, "/macaw/proxy/geo.map/tiles/" <> _} =
             Proxy.path("geo.map", route, %{"x" => "1", "y" => "2", "z" => "3"})
  end

  @tag verifies: "assets-proxy-digest"
  test "assets-proxy-digest: a route's path carries its digest, one per template and types" do
    route = %{name: "tiles", url: "https://tiles.example/{z}/{x}/{y}.png", types: ["image/png"]}
    values = %{"z" => "1", "x" => "0", "y" => "0"}

    {:ok, full} = Macaw.Layers.Document.digest({route.url, route.types})
    assert Proxy.digest(route) == {:ok, binary_part(full, 0, 16)}

    assert Proxy.path("geo.map", route, values) ==
             {:ok, "/macaw/proxy/geo.map/tiles/#{binary_part(full, 0, 16)}?x=0&y=0&z=1"}

    # One name, another template or other types: another route, another path.
    other = %{route | url: "https://other.example/{z}/{x}/{y}.png"}
    webp = %{route | types: ["image/webp"]}
    paths = for r <- [route, other, webp], do: elem(Proxy.path("geo.map", r, values), 1)
    assert paths == Enum.uniq(paths)
    assert Proxy.digest(route) == Proxy.digest(%{route | name: "renamed"})

    assert {:error, {:bad_route, [_ | _]}} =
             Proxy.path("geo.map", %{route | types: [self()]}, values)
  end

  @tag verifies: "isolation-access"
  test "contained isolation needs the four transitions; access is a capability or nil" do
    assert {:ok, %{isolation: :contained}} = Component.declarations(Scene, %{})
    assert Component.contained?(Scene)
    refute Component.contained?(Uncontained)
    assert Component.transitions() == [init: 2, delivery: 3, size: 2, bound: 3]

    assert Component.declarations(Uncontained, %{}) ==
             {:error, [{[:isolation], {:missing, ["init/2", "delivery/3", "size/2", "bound/3"]}}]}

    assert {:ok, %{access: "metrics.read"}} = new(access: "metrics.read")
    assert {:error, [{[:access], :bad_name}]} = new(access: :admin)
  end

  @tag verifies: "isolation-requests"
  test "isolation-requests: names, each once, of a contained component with request/2" do
    assert {:ok, %{requests: []}} = new([])

    assert {:ok, %{requests: ["arm", "key"]}} =
             new(isolation: :contained, requests: ["arm", "key"])

    assert {:error, faults} = new(isolation: :contained, requests: ["arm", "arm", ""])
    assert Enum.sort(faults) == [{[:requests], {:duplicate, "arm"}}, {[:requests, 2], :bad_name}]

    assert new(isolation: :contained, requests: "arm") ==
             {:error, [{[:requests], {:not_a_list, "arm"}}]}

    assert new(requests: ["arm"]) == {:error, [{[:requests], :not_contained}]}

    assert Component.format_fault({[:requests], :not_contained}) ==
             "requests: is answered by a contained value: needs isolation: :contained"

    assert Declarations.new([isolation: :contained, requests: ["arm"]], Scene) ==
             {:error, [{[:requests], {:missing, ["request/2"]}}]}

    assert {:ok, %{requests: ["arm", "key"]}} = Component.declarations(Honest.Glide, %{})
  end
end
