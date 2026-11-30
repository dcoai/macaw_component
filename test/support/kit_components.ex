defmodule Macaw.Component.Test.Kit do
  @moduledoc false
  # Shared markup for the kit's test components: the drawn notice for every state but live.
  alias Macaw.Component.Drawn

  def drawn_or(%{drawn: :live}, live), do: {:safe, live}
  def drawn_or(%{drawn: state, context: context}, _live), do: Drawn.render(state, context)

  # Client.event/3's attributes as markup text.
  def wire(attrs),
    do: attrs |> Phoenix.HTML.attributes_escape() |> Phoenix.HTML.safe_to_string()
end

defmodule Macaw.Component.Test.Honest.Prose do
  @moduledoc false
  # Content with headings from the context, ids from the instance, a slot and a bindable
  # parameter it never reads in its declarations, set by a default action.
  use Macaw.Component, name: "test.honest.prose", kinds: [:content]
  alias Macaw.Component.{Client, Context, Test.Kit}

  @impl true
  def parameters,
    do: %{
      "emphasis" => %{
        type: :category,
        values: ["none", "strong"],
        default: "none",
        bindable: true
      }
    }

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{"sections" => %{requires: %{"title" => %{type: :text}}}},
       reading: :read,
       words: 12,
       events: ["open"],
       actions: [%{on: "open", set: "emphasis", value: {:event, [:value, "emphasis"]}}]}

  @impl true
  def budget("sections", _settings, {w, _h}), do: max(1, trunc(w / 100))

  @impl true
  def render(:content, assigns) do
    ctx = assigns.context
    h = Context.heading(ctx, 0)
    h2 = Context.heading(ctx, 1)

    Kit.drawn_or(
      assigns,
      ~s(<article id="#{Context.id(ctx, "body")}"><#{h}>Notes</#{h}><p>Some prose.</p>) <>
        ~s(<section id="#{Context.id(ctx, "s-1")}"><#{h2}>First</#{h2}><p>More.</p>) <>
        ~s(<button type="button"#{Kit.wire(Client.event(ctx, "open", value: %{"emphasis" => "strong"}, identity: %{"sectionId" => "s-1"}))}>Open</button>) <>
        ~s(</section></article>)
    )
  end
end

defmodule Macaw.Component.Test.Honest.Menu do
  @moduledoc false
  use Macaw.Component, name: "test.honest.menu", kinds: [:navigation, :content]
  alias Macaw.Component.{Context, Test.Kit}

  @impl true
  def render(:navigation, assigns) do
    ctx = assigns.context

    Kit.drawn_or(
      assigns,
      ~s(<nav aria-label="Site"><ul><li><a href="/" aria-current="page">Home</a></li>) <>
        ~s(<li><button type="button" aria-expanded="false" aria-controls="#{Context.id(ctx, "more")}">More</button>) <>
        ~s(<ul id="#{Context.id(ctx, "more")}" hidden><li><a href="/about">About</a></li></ul></li></ul></nav>)
    )
  end

  def render(:content, assigns),
    do:
      Kit.drawn_or(
        assigns,
        ~s(<ul class="links"><li><a href="https://elsewhere.example/">Elsewhere</a></li></ul>)
      )
end

defmodule Macaw.Component.Test.Honest.Field do
  @moduledoc false
  use Macaw.Component, name: "test.honest.field", kinds: [:control]
  alias Macaw.Component.{Context, Test.Kit}

  @impl true
  def declarations(_settings), do: {:ok, events: ["submit"], observes: [:activate]}

  @impl true
  def render(:control, assigns) do
    id = Context.id(assigns.context, "name")

    Kit.drawn_or(
      assigns,
      ~s(<form action="/search"><label for="#{id}">Name</label><input id="#{id}" type="text" name="q">) <>
        ~s(<button type="submit" aria-pressed="false">Go</button></form>)
    )
  end
end

defmodule Macaw.Component.Test.Honest.Tabs do
  @moduledoc false
  use Macaw.Component, name: "test.honest.tabs", kinds: [:container]
  alias Macaw.Component.{Context, Test.Kit}

  @impl true
  def render(:container, assigns) do
    ctx = assigns.context
    tab = Context.id(ctx, "tab-1")
    panel = Context.id(ctx, "panel-1")

    Kit.drawn_or(
      assigns,
      ~s(<div role="tablist" aria-label="Views"><button role="tab" id="#{tab}" aria-controls="#{panel}" aria-selected="true">One</button>) <>
        ~s(<button role="tab" tabindex="-1" id="#{Context.id(ctx, "tab-2")}" aria-controls="#{panel}">Two</button></div>) <>
        ~s(<div role="tabpanel" id="#{panel}" aria-labelledby="#{tab}"><p>Pane</p></div>)
    )
  end
end

defmodule Macaw.Component.Test.Honest.Swatch do
  @moduledoc false
  # Data colors with a cue, drawing colors from roles.
  use Macaw.Component, name: "test.honest.swatch", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @impl true
  def render(:content, assigns) do
    Kit.drawn_or(
      assigns,
      ~s(<svg role="img" aria-label="Legend" viewBox="0 0 20 10"><rect fill="#1f77b4" data-mw-cue="label" width="5" height="5"></rect>) <>
        ~s(<rect fill="var\(--mw-good\)" stroke="currentColor" width="5" height="5" x="10"></rect></svg><p>Blue: ours</p>)
    )
  end
end

defmodule Macaw.Component.Test.Honest.Scene do
  @moduledoc false
  use Macaw.Component, name: "test.honest.scene", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @impl true
  def parameters, do: %{"zoom" => %{type: :number, default: 1, bindable: true}}

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained, writes: %{"camera" => :camera}}

  @impl true
  def init(settings, context), do: %{zoom: settings["zoom"], size: context.size, frames: 0}
  @impl true
  def delivery(value, _slot, _delivery), do: %{value | frames: value.frames + 1}
  @impl true
  def size(value, size), do: %{value | size: size}
  @impl true
  def bound(value, "zoom", zoom), do: %{value | zoom: zoom}

  @impl true
  def render(:content, assigns),
    do: Kit.drawn_or(assigns, "<p>Scene at zoom #{inspect(assigns.value.zoom)}</p>")
end

defmodule Macaw.Component.Test.Optional do
  @moduledoc false
  # Three bindable parameters with no value by default. Its "reads" setting names the one
  # its declarations read, which is the flaw; "" reads none.
  use Macaw.Component, name: "test.optional", kinds: [:content]
  alias Macaw.Component.Drawn

  @impl true
  def parameters do
    %{
      "reads" => %{type: :category, values: ["", "low", "note", "tone"], default: ""},
      "low" => %{type: :number, default: nil, bindable: true},
      "note" => %{type: :text, default: nil, bindable: true},
      "tone" => %{type: :category, default: nil, bindable: true}
    }
  end

  @impl true
  def declarations(%{"reads" => ""}), do: {:ok, []}

  def declarations(%{"reads" => name} = settings),
    do: {:ok, events: ["#{name}-#{inspect(settings[name])}"]}

  @impl true
  def render(:content, %{drawn: :live}), do: {:safe, "<p>Optional</p>"}
  def render(:content, assigns), do: Drawn.render(assigns.drawn, assigns.context)
end

defmodule Macaw.Component.Test.Broken do
  @moduledoc false
  # Honest in every kind unless its "flaw" setting names a rule to break.
  use Macaw.Component, name: "test.broken", kinds: [:navigation, :content, :control, :container]
  alias Macaw.Component.{Client, Context, Drawn, Test.Kit}

  @flaws ~w(none impure reads_bindable no_nav unnamed_nav menu_role no_control no_container
            canvas hook_everywhere script_everywhere live_region token empty style_attribute
            style_element inline_script onclick javascript_url foreign_img foreign_srcset
            fixed_heading top_h3 img_no_alt unnamed_button bad_state dangling_reference
            unnamed_svg positive_tabindex composite_two_stops literal_fill bad_cue
            duplicate_id unstable_id unprefixed_id blank_drawn bad_budget bad_order
            bad_action wire_everywhere undeclared_wire foreign_wire bad_wire blank_reduced
            unstable_ratio undeclared_request foreign_instance bad_requests bad_reducer
            falling_budget falling_reducer blank_locale undeclared_rows foreign_rows
            blank_selected unstable_selected unstable_unselected)

  def flaws, do: @flaws

  @impl true
  def parameters do
    %{
      "flaw" => %{type: :category, values: @flaws, default: "none"},
      "mood" => %{type: :category, values: ["calm", "loud"], default: "calm", bindable: true}
    }
  end

  @impl true
  def declarations(%{"flaw" => "impure"}), do: {:ok, events: ["e#{System.unique_integer()}"]}
  def declarations(%{"flaw" => "reads_bindable", "mood" => mood}), do: {:ok, events: [mood]}

  # A wire naming a declared event, from another instance.
  def declarations(%{"flaw" => flaw}) when flaw in ["foreign_wire", "foreign_rows"],
    do: {:ok, events: ["pick"]}

  # An action setting a parameter that isn't bindable.
  def declarations(%{"flaw" => "bad_action"}),
    do: {:ok, events: ["pick"], actions: [%{on: "pick", set: "flaw", value: {:event, :value}}]}

  def declarations(%{"flaw" => flaw})
      when flaw in ["bad_budget", "bad_order", "bad_reducer", "falling_budget", "falling_reducer"],
      do: {:ok, slots: %{"rows" => %{}}}

  def declarations(_settings), do: {:ok, []}

  @impl true
  def budget(_slot, %{"flaw" => "bad_budget"}, _size), do: 0
  def budget(_slot, _settings, _size), do: 10

  @impl true
  def reducer(_slot, %{"flaw" => "bad_reducer"}, {width, _height}), do: {"m4", width - width}
  def reducer(_slot, _settings, _size), do: nil

  # The context-taking arities (spec/01 §1.4): a budget and a reducer's count that fall as
  # the pixel ratio rises; every other flaw reads the size-only arities.
  @impl true
  def budget(_slot, %{"flaw" => "falling_budget"}, _size, context),
    do: max(1, trunc(20 / context.ratio))

  def budget(slot, settings, size, _context), do: budget(slot, settings, size)

  @impl true
  def reducer(_slot, %{"flaw" => "falling_reducer"}, {width, _height}, context),
    do: {"m4", max(1, trunc(width / context.ratio))}

  def reducer(slot, settings, size, _context), do: reducer(slot, settings, size)

  @impl true
  def order(_slot, %{"flaw" => "bad_order"}), do: [{"p50", :down}, {"p50", :asc}]
  def order(_slot, _settings), do: [{"p50", :desc}]

  @impl true
  def render(kind, %{settings: %{"flaw" => flaw}, drawn: drawn, context: ctx} = assigns) do
    cond do
      flaw == "blank_drawn" and drawn != :live ->
        {:safe, ""}

      drawn != :live and
          flaw not in ~w(hook_everywhere script_everywhere live_region token canvas) ->
        Drawn.render(drawn, ctx)

      true ->
        {:safe, markup(kind, flaw, ctx, assigns)}
    end
  end

  defp markup(kind, flaw, ctx, _assigns) do
    case {kind, flaw} do
      {:navigation, "no_nav"} ->
        ~s(<div><a href="/">Home</a></div>)

      {:navigation, "unnamed_nav"} ->
        ~s(<nav><a href="/">Home</a></nav>)

      {:navigation, "menu_role"} ->
        ~s(<nav aria-label="Site"><ul role="menu"><li><a href="/">Home</a></li></ul></nav>)

      {:control, "no_control"} ->
        ~s(<p>Nothing to press</p>)

      {:container, "no_container"} ->
        ~s(<div><p>Pane</p></div>)

      {_kind, "empty"} ->
        ""

      {_kind, "blank_reduced"} when ctx.motion == :reduce ->
        ""

      # Writes only in English: nothing under another locale.
      {_kind, "blank_locale"} when ctx.preferences.locale.decimal != "." ->
        ""

      # Draws nothing once something is selected.
      {_kind, "blank_selected"} when ctx.selection != nil ->
        ""

      {:content, "top_h3"} ->
        ~s(<#{Context.heading(ctx, 1)}>Title</#{Context.heading(ctx, 1)}><p>Text</p>)

      {kind, _} ->
        base(kind, ctx) <> extra(flaw, ctx)
    end
  end

  defp base(:navigation, _ctx), do: ~s(<nav aria-label="Site"><a href="/">Home</a></nav>)

  defp base(:control, ctx),
    do:
      ~s(<label for="#{Context.id(ctx, "q")}">Query</label><input id="#{Context.id(ctx, "q")}" type="text">)

  defp base(:container, _ctx), do: ~s(<details><summary>More</summary><p>Pane</p></details>)

  defp base(:content, ctx),
    do: ~s(<#{Context.heading(ctx, 0)}>Title</#{Context.heading(ctx, 0)}><p>Text</p>)

  defp extra("none", _ctx), do: ""

  defp extra(flaw, _ctx)
       when flaw in ~w(impure reads_bindable no_nav unnamed_nav menu_role no_control no_container bad_budget bad_order bad_reducer blank_drawn top_h3 falling_budget falling_reducer),
       do: ""

  defp extra("canvas", _ctx), do: "<canvas></canvas>"
  defp extra("wire_everywhere", _ctx), do: ~s(<button type="button" phx-click="go">Go</button>)

  defp extra("undeclared_wire", ctx),
    do: ~s(<button type="button"#{Kit.wire(Client.event(ctx, "ghost"))}>Go</button>)

  defp extra("foreign_wire", ctx),
    do:
      ~s(<button type="button"#{Kit.wire(Client.event(%{ctx | instance: "other"}, "pick"))}>Go</button>)

  # The two above through row_event/2 (#80): the kit reads a row's wire as event/3's.
  defp extra("undeclared_rows", ctx), do: rows(Client.events(ctx, "ghost"))
  defp extra("foreign_rows", ctx), do: rows(Client.events(%{ctx | instance: "other"}, "pick"))

  defp extra("blank_reduced", _ctx), do: ""
  defp extra("blank_locale", _ctx), do: ""
  defp extra("blank_selected", _ctx), do: ""

  # Another render each time under a selection, or each time under none.
  defp extra("unstable_selected", %{selection: nil}), do: ""
  defp extra("unstable_unselected", %{selection: nil}), do: unique()
  defp extra("unstable_selected", _ctx), do: unique()
  defp extra("unstable_unselected", _ctx), do: ""

  defp extra("unstable_ratio", %{ratio: 1}), do: ""

  defp extra("unstable_ratio", _ctx), do: unique()

  defp extra("undeclared_request", ctx),
    do: ~s(<div data-mw-instance="#{ctx.instance}" data-mw-requests='["ghost"]'></div>)

  defp extra("foreign_instance", _ctx),
    do: ~s(<div data-mw-instance="other" data-mw-requests="[]"></div>)

  defp extra("bad_requests", _ctx), do: ~s(<div data-mw-requests="arm"></div>)
  defp extra("bad_wire", _ctx), do: ~s(<button type="button" phx-value-mw="nope">Go</button>)
  defp extra("hook_everywhere", _ctx), do: ~s(<div phx-hook="Chart"></div>)
  defp extra("script_everywhere", _ctx), do: ~s(<script src="/app.js"></script>)
  defp extra("live_region", _ctx), do: ~s(<div aria-live="polite"></div>)
  defp extra("token", _ctx), do: ~s(<div data-mw-token="t1"></div>)
  defp extra("style_attribute", _ctx), do: ~s(<p style="color: red">x</p>)
  defp extra("style_element", _ctx), do: "<style>p{}</style>"
  defp extra("inline_script", _ctx), do: "<script>alert(1)</script>"
  defp extra("onclick", _ctx), do: ~s|<p onclick="go()">x</p>|
  defp extra("javascript_url", _ctx), do: ~s|<a href="javascript:go()">x</a>|
  defp extra("foreign_img", _ctx), do: ~s(<img alt="x" src="https://cdn.example/x.png">)

  defp extra("foreign_srcset", _ctx),
    do: ~s(<img alt="x" src="/x.png" srcset="/x.png 1x, //cdn.example/x2.png 2x">)

  defp extra("fixed_heading", _ctx), do: "<h3>Fixed</h3>"
  defp extra("img_no_alt", _ctx), do: ~s(<img src="/x.png">)
  defp extra("unnamed_button", _ctx), do: ~s(<button type="button"></button>)
  defp extra("bad_state", _ctx), do: ~s(<button type="button" aria-pressed="yes">B</button>)

  defp extra("dangling_reference", _ctx),
    do: ~s(<button type="button" aria-controls="nowhere">B</button>)

  defp extra("unnamed_svg", _ctx), do: ~s(<svg role="img"></svg>)
  defp extra("positive_tabindex", _ctx), do: ~s(<p tabindex="2">x</p>)

  defp extra("composite_two_stops", _ctx),
    do: ~s(<div role="toolbar" aria-label="T"><button>A</button><button>B</button></div>)

  defp extra("literal_fill", _ctx),
    do: ~s(<svg role="img" aria-label="x"><rect fill="#ff0000"></rect></svg>)

  defp extra("bad_cue", _ctx),
    do: ~s(<svg role="img" aria-label="x"><rect fill="#ff0000" data-mw-cue="hue"></rect></svg>)

  defp extra("duplicate_id", ctx),
    do: ~s(<p id="#{Context.id(ctx, "d")}">a</p><p id="#{Context.id(ctx, "d")}">b</p>)

  defp extra("unstable_id", ctx),
    do: ~s(<p id="#{Context.id(ctx, "u#{System.unique_integer([:positive])}")}">a</p>)

  defp extra("unprefixed_id", _ctx), do: ~s(<p id="fixed">a</p>)

  defp unique, do: ~s(<p>Drawn #{System.unique_integer([:positive])}</p>)

  defp rows(events), do: "<ul>" <> Macaw.Component.Test.Rows.buttons(events) <> "</ul>"
end

defmodule Macaw.Component.Test.Broken.Scene do
  @moduledoc false
  # A contained component whose value is impure: equal inputs, different values.
  use Macaw.Component, name: "test.broken.scene", kinds: [:content]

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def init(_settings, _context), do: %{seed: System.unique_integer()}
  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, _name, _new), do: value

  @impl true
  def render(:content, _assigns), do: {:safe, "<p>Scene</p>"}
end

defmodule Macaw.Component.Test.Chart do
  @moduledoc false
  # A visual: an SVG image, named and described, a table beside it, one tab stop, and a
  # drawn token that follows the data. Its "flaw" setting breaks one visual rule.
  use Macaw.Component, name: "test.chart", kinds: [:content]
  alias Macaw.Component.{Context, Drawn, Mode}

  @flaws ~w(none no_image unnamed_image undescribed no_table unnamed_table unscoped
            two_stops no_token constant_token canvas_everywhere)

  def flaws, do: @flaws

  @impl true
  def parameters, do: %{"flaw" => %{type: :category, values: @flaws, default: "none"}}

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{"points" => %{requires: %{"v" => %{type: :number}}}},
       events: ["pick"],
       reading: :scan}

  @impl true
  def render(:content, %{drawn: drawn, context: ctx}) when drawn != :live,
    do: Drawn.render(drawn, ctx)

  def render(:content, %{settings: %{"flaw" => flaw}, context: ctx, deliveries: deliveries}) do
    rows = deliveries |> Map.fetch!("points") |> Macaw.Data.Delivery.rows!()
    desc = Context.id(ctx, "desc")
    token = if flaw == "constant_token", do: "t", else: Integer.to_string(:erlang.phash2(rows))

    token_attr =
      if Mode.allows?(ctx.mode, :tokens) and flaw != "no_token",
        do: ~s( data-mw-token="#{token}"),
        else: ""

    name = if flaw == "unnamed_image", do: "", else: ~s( aria-label="Values")
    described = if flaw == "undescribed", do: "", else: ~s( aria-describedby="#{desc}")
    role = if flaw == "no_image", do: "", else: ~s( role="img")
    stop = if flaw == "two_stops", do: ~s(<button type="button">Zoom</button>), else: ""
    canvas = if flaw == "canvas_everywhere", do: "<canvas></canvas>", else: ""

    image =
      ~s(<svg#{role}#{name}#{described} tabindex="0" viewBox="0 0 100 50"#{token_attr}>) <>
        Enum.map_join(Enum.with_index(rows), "", fn {%{v: v}, i} ->
          ~s(<rect x="#{i * 10}" y="0" width="8" height="#{v}" fill="var\(--mw-series-1\)"></rect>)
        end) <>
        "</svg>"

    caption = if flaw == "unnamed_table", do: "", else: "<caption>Values</caption>"
    scope = if flaw == "unscoped", do: "", else: ~s( scope="col")

    table =
      if flaw == "no_table",
        do: "",
        else:
          ~s(<table>#{caption}<thead><tr><th#{scope}>Value</th></tr></thead><tbody>) <>
            Enum.map_join(rows, "", fn %{v: v} -> "<tr><td>#{v}</td></tr>" end) <>
            "</tbody></table>"

    {:safe, image <> canvas <> stop <> ~s(<p id="#{desc}">#{length(rows)} values</p>) <> table}
  end
end

defmodule Macaw.Component.Test.Honest.Bound do
  @moduledoc false
  # A table of a bound slot, reading each role's field from the context's bindings and
  # heading each column with its field's name.
  use Macaw.Component, name: "test.honest.bound", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.{Delivery, Table}

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{
         "points" => %{
           requires: %{"label" => %{type: :category}, "values" => %{type: :number, many: true}}
         }
       }}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    fields = [
      Context.field(ctx, "points", "label") | Context.field(ctx, "points", "values")
    ]

    points = Map.fetch!(deliveries, "points")
    rows = Delivery.named_rows!(points)
    caption = if points.served.stale, do: "Points, out of date", else: "Points"

    Kit.drawn_or(
      assigns,
      ~s(<table><caption>#{caption}</caption><thead><tr>) <>
        Enum.map_join(fields, "", &~s(<th scope="col">#{&1}</th>)) <>
        "</tr></thead><tbody>" <>
        Enum.map_join(rows, "", fn row ->
          "<tr>" <> Enum.map_join(fields, "", &"<td>#{Table.get(row, &1)}</td>") <> "</tr>"
        end) <> "</tbody></table>"
    )
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Broken.Bound do
  @moduledoc false
  # As Honest.Bound, but its values column reads the field "v" whatever the binding says.
  use Macaw.Component, name: "test.broken.bound", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.{Delivery, Table}

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{
         "points" => %{
           requires: %{"label" => %{type: :category}, "values" => %{type: :number, many: true}}
         }
       }}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    label = Context.field(ctx, "points", "label")
    rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

    Kit.drawn_or(
      assigns,
      ~s(<table><caption>Points</caption><thead><tr><th scope="col">#{label}</th>) <>
        ~s(<th scope="col">Value</th></tr></thead><tbody>) <>
        Enum.map_join(rows, "", fn row ->
          "<tr><td>#{Table.get(row, label)}</td><td>#{Table.get(row, "v")}</td></tr>"
        end) <> "</tbody></table>"
    )
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Ordered do
  @moduledoc false
  # Asks for whatever order the settings hold, over a slot with a role of each sort.
  use Macaw.Component, name: "test.ordered", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @impl true
  def parameters, do: %{"answer" => %{type: :term, default: []}}

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{
         "rows" => %{
           requires: %{
             "t" => %{type: :time, window: true},
             "when" => %{type: :time, window: true, optional: true},
             "value" => %{type: :number},
             "other" => %{type: [:number, :text]},
             "label" => %{type: :text, optional: true},
             "values" => %{type: :number, many: true, optional: true},
             "at" => %{type: :point, optional: true},
             "mixed" => %{type: [:number, :term], optional: true}
           }
         }
       }}

  @impl true
  def order(_slot, %{"answer" => answer}), do: answer

  @impl true
  def render(:content, assigns), do: Kit.drawn_or(assigns, "<p>Rows</p>")
end

defmodule Macaw.Component.Test.Honest.Units do
  @moduledoc false
  # A bound table that needs each value's unit to draw, as frio's outlook does (#19): it
  # reads the unit from the slot's schema in its context, and with none it draws invalid
  # rather than guess.
  use Macaw.Component, name: "test.honest.units", kinds: [:content]
  alias Macaw.Component.{Context, Drawn, Test.Kit}
  alias Macaw.Data.{Delivery, Table}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"points" => %{requires: %{"values" => %{type: :number, many: true}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    fields = Context.field(ctx, "points", "values")
    units = Enum.map(fields, &Context.unit(ctx, "points", &1))

    if nil in units do
      Drawn.render(:invalid, ctx)
    else
      rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

      Kit.drawn_or(
        assigns,
        ~s(<table><caption>Points</caption><thead><tr>) <>
          Enum.map_join(Enum.zip(fields, units), "", fn {f, u} ->
            ~s[<th scope="col">#{f} (#{u})</th>]
          end) <>
          "</tr></thead><tbody>" <>
          Enum.map_join(rows, "", fn row ->
            "<tr>" <> Enum.map_join(fields, "", &"<td>#{Table.get(row, &1)}</td>") <> "</tr>"
          end) <> "</tbody></table>"
      )
    end
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Honest.Versioned do
  @moduledoc false
  # A bound table that checks a delivery's schema version against its slot's schema, as
  # macaw_frame's Frame does (#66): a delivery naming another version than the context's
  # schema for the slot draws invalid, so a rename that kept the old version would show.
  use Macaw.Component, name: "test.honest.versioned", kinds: [:content]
  alias Macaw.Component.{Context, Drawn, Test.Kit}
  alias Macaw.Data.{Delivery, Schema, Table}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"points" => %{requires: %{"values" => %{type: :number, many: true}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    points = Map.fetch!(deliveries, "points")

    if versioned?(points, Map.get(ctx.schemas, "points")) do
      fields = Context.field(ctx, "points", "values")
      rows = Delivery.named_rows!(points)

      Kit.drawn_or(
        assigns,
        ~s(<table><caption>Points</caption><thead><tr>) <>
          Enum.map_join(fields, "", &~s(<th scope="col">#{&1}</th>)) <>
          "</tr></thead><tbody>" <>
          Enum.map_join(rows, "", fn row ->
            "<tr>" <> Enum.map_join(fields, "", &"<td>#{Table.get(row, &1)}</td>") <> "</tr>"
          end) <> "</tbody></table>"
      )
    else
      Drawn.render(:invalid, ctx)
    end
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")

  defp versioned?(%Delivery{schema: nil}, _schema), do: true

  defp versioned?(%Delivery{schema: version}, %Schema{} = schema),
    do: Schema.version(schema) == version

  defp versioned?(%Delivery{}, nil), do: false
end

defmodule Macaw.Component.Test.Honest.Glide do
  @moduledoc false
  # A contained component with every optional callback (spec/02 §7.1–§7.4): it eases the
  # count of rows it shows to each delivery's count on the easing clock, at once under
  # reduced motion (spec/02 §2), carries its count across a re-initialization, and
  # answers its hook's "arm" and "key" requests.
  use Macaw.Component, name: "test.honest.glide", kinds: [:content]
  alias Macaw.Component.Test.Kit
  alias Macaw.Data.Delivery

  @duration 100

  def duration, do: @duration

  @impl true
  def declarations(_settings),
    do:
      {:ok, isolation: :contained, requests: ["arm", "key"], slots: %{"rows" => %{requires: %{}}}}

  @impl true
  def init(_settings, context),
    do: %{
      glide: true,
      shown: 0,
      target: 0,
      from: 0,
      started: nil,
      ms: nil,
      armed: false,
      size: context.size,
      motion: context.motion
    }

  @impl true
  def init(settings, context, %{glide: true} = from),
    do: %{init(settings, context) | shown: from.shown, target: from.target}

  def init(settings, context, _other), do: init(settings, context)

  @impl true
  def delivery(value, _slot, delivery) do
    count = delivery |> Delivery.rows() |> elem(1) |> length()

    case value do
      %{ms: nil} -> %{value | target: count, shown: count, started: nil}
      %{motion: :reduce} -> %{value | target: count, shown: count, started: nil}
      %{ms: ms} -> %{value | target: count, from: value.shown, started: ms}
    end
  end

  @impl true
  def size(value, size), do: %{value | size: size}
  @impl true
  def bound(value, _name, _new), do: value

  @impl true
  def clock(value, ms), do: %{value | ms: ms}

  @impl true
  def tick_interval(%{started: nil}), do: nil
  def tick_interval(_value), do: 16

  @impl true
  def tick(%{started: nil} = value, ms), do: %{value | ms: ms}

  def tick(%{started: started} = value, ms) when ms - started >= @duration,
    do: %{value | shown: value.target, started: nil, ms: ms}

  def tick(value, ms) do
    shown = value.from + div((value.target - value.from) * (ms - value.started), @duration)
    %{value | shown: shown, ms: ms}
  end

  @impl true
  def request(value, {"arm", _payload}), do: {:armed, %{value | armed: true}}
  def request(value, {"key", payload}), do: {%{at: payload, shown: value.shown}, value}
  def request(value, {name, _payload}), do: {{:unknown, name}, value}

  @impl true
  def render(:content, assigns),
    do:
      Kit.drawn_or(
        assigns,
        "<p>Showing #{assigns.value.shown} of #{assigns.value.target} rows</p>"
      )
end

defmodule Macaw.Component.Test.Broken.Ticks do
  @moduledoc false
  # tick/2 and clock/2 without tick_interval/1: never ticked, its ease never moves on.
  use Macaw.Component, name: "test.broken.ticks", kinds: [:content]

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def init(_settings, _context), do: %{steps: 0}
  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, _name, _new), do: value
  @impl true
  def tick(value, _ms), do: %{value | steps: value.steps + 1}
  @impl true
  def clock(value, _ms), do: value

  @impl true
  def render(:content, _assigns), do: {:safe, "<p>Ticks</p>"}
end

defmodule Macaw.Component.Test.Broken.Callbacks do
  @moduledoc false
  # Every optional callback, each broken as its "flaw" setting says: "interval" answers a
  # zero interval, "tick" an impure tick, "init" an impure re-initialization; its "arm"
  # request answers no pair and its "key" request answers impurely.
  use Macaw.Component, name: "test.broken.callbacks", kinds: [:content]

  @impl true
  def parameters,
    do: %{"flaw" => %{type: :category, values: ["interval", "tick", "init"], default: "tick"}}

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained, requests: ["arm", "key"]}

  @impl true
  def init(settings, _context), do: %{flaw: settings["flaw"]}
  @impl true
  def init(%{"flaw" => "init"} = settings, context, _from),
    do: Map.put(init(settings, context), :seed, System.unique_integer())

  def init(settings, context, _from), do: init(settings, context)

  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, _name, _new), do: value

  @impl true
  def tick_interval(%{flaw: "interval"}), do: 0
  def tick_interval(_value), do: 16

  @impl true
  def tick(%{flaw: "tick"} = value, _ms), do: Map.put(value, :seed, System.unique_integer())
  def tick(value, _ms), do: value

  @impl true
  def request(_value, {"arm", _payload}), do: :armed
  def request(value, {"key", _payload}), do: {System.unique_integer(), value}

  @impl true
  def render(:content, _assigns), do: {:safe, "<p>Callbacks</p>"}
end

defmodule Macaw.Component.Test.Honest.Design do
  @moduledoc false
  # A contained component whose settings are a document (spec/01 §1.1, §1.4): its
  # design's variables are its qualified parameters "vars.<name>", and its slot's reducer
  # follows the design's mark at the plot's width.
  use Macaw.Component, name: "test.honest.design", kinds: [:content]
  alias Macaw.Component.Test.Kit
  alias Macaw.Data.Delivery

  @impl true
  def parameters,
    do: %{
      "design" => %{type: {:document, :design}, default: %{"mark" => "line", "vars" => %{}}},
      "title" => %{type: :text, default: "Chart", bindable: true}
    }

  @impl true
  def declarations(_settings),
    do: {:ok, isolation: :contained, slots: %{"rows" => %{requires: %{}}}}

  @impl true
  def variables(%{"design" => %{"vars" => vars}}) when is_map(vars),
    do: {:ok, Map.new(vars, fn {name, declaration} -> {"vars." <> name, declaration} end)}

  def variables(_settings), do: {:error, [{["design", "vars"], {:type, :map}}]}

  @impl true
  def reducer("rows", %{"design" => %{"mark" => "line"}}, {width, _h}),
    do: {"m4", max(ceil(width), 1)}

  def reducer("rows", %{"design" => %{"mark" => "sum"}}, _size), do: :none
  def reducer(_slot, _settings, _size), do: nil

  # At the context's pixel ratio (spec/01 §1.4): a line keeps each device pixel column,
  # and the rows budget is one row a device pixel across.
  @impl true
  def reducer("rows", %{"design" => %{"mark" => "line"}}, {width, _h}, context),
    do: {"m4", max(ceil(width * context.ratio), 1)}

  def reducer(slot, settings, size, _context), do: reducer(slot, settings, size)

  @impl true
  def budget("rows", _settings, {width, _h}, context), do: max(ceil(width * context.ratio), 1)

  @impl true
  def init(settings, _context), do: %{title: settings["title"], vars: %{}, rows: 0}
  @impl true
  def delivery(value, _slot, delivery),
    do: %{value | rows: delivery |> Delivery.rows() |> elem(1) |> length()}

  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, "title", title), do: %{value | title: title}
  def bound(value, name, new), do: %{value | vars: Map.put(value.vars, name, new)}

  @impl true
  def render(:content, assigns),
    do:
      Kit.drawn_or(
        assigns,
        "<p>#{assigns.value.title}: #{assigns.value.rows} rows, #{map_size(assigns.value.vars)} bound</p>"
      )
end

defmodule Macaw.Component.Test.Broken.Design do
  @moduledoc false
  # A document component whose bound/3 is impure for a qualified parameter alone, so the
  # kit's :contained check finds it only by binding the qualified parameters.
  use Macaw.Component, name: "test.broken.design", kinds: [:content]

  @impl true
  def parameters, do: %{"design" => %{type: {:document, :design}, default: %{}}}

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def variables(%{"design" => design}),
    do: {:ok, Map.new(design, fn {name, declaration} -> {"vars." <> name, declaration} end)}

  @impl true
  def init(_settings, _context), do: %{}
  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, "vars." <> _name, _new), do: Map.put(value, :seed, System.unique_integer())

  @impl true
  def render(:content, _assigns), do: {:safe, "<p>Design</p>"}
end

defmodule Macaw.Component.Test.Spark do
  @moduledoc false
  # A sparkline's render (spec/02 §5.1): a `<span>` holding a named `<svg role="img">`
  # described by a visually hidden summary, no table and no tab stop, and a drawn token
  # that follows the data. Its "flaw" setting breaks one phrasing rule. Test.Inline
  # declares it inline; Test.Block renders the same markup undeclared.
  alias Macaw.Component.{Context, Drawn, Mode}

  @flaws ~w(none tab_stop button block)

  def parameters, do: %{"flaw" => %{type: :category, values: @flaws, default: "none"}}

  def declarations,
    do: {:ok, slots: %{"points" => %{requires: %{"v" => %{type: :number}}}}, reading: :glance}

  def render(%{drawn: drawn, context: ctx}) when drawn != :live, do: Drawn.render(drawn, ctx)

  def render(%{settings: %{"flaw" => flaw}, context: ctx, deliveries: deliveries}) do
    rows = deliveries |> Map.fetch!("points") |> Macaw.Data.Delivery.rows!()
    values = Enum.map(rows, & &1.v)
    summary = Context.id(ctx, "summary")

    token =
      if Mode.allows?(ctx.mode, :tokens),
        do: ~s( data-mw-token="#{:erlang.phash2(rows)}"),
        else: ""

    stop = if flaw == "tab_stop", do: ~s( tabindex="0"), else: ""
    button = if flaw == "button", do: ~s(<button type="button">Zoom</button>), else: ""
    {open, close} = if flaw == "block", do: {"<div>", "</div>"}, else: {"", ""}

    {:safe,
     ~s(<span class="spark" id="#{Context.id(ctx, "spark")}">) <>
       ~s(<svg role="img" aria-label="Values" aria-describedby="#{summary}"#{stop} viewBox="0 0 100 20"#{token}>) <>
       Enum.map_join(Enum.with_index(values), "", fn {v, i} ->
         ~s(<rect x="#{i * 10}" y="0" width="8" height="#{v}" fill="var\(--mw-series-1\)"></rect>)
       end) <>
       "</svg>" <>
       button <>
       open <>
       ~s(<span class="mw-visually-hidden" id="#{summary}">#{length(values)} values, from #{List.first(values)} to #{List.last(values)}</span>) <>
       close <> "</span>"}
  end
end

defmodule Macaw.Component.Test.Inline do
  @moduledoc false
  # A sparkline declared inline: the visual set asks it for phrasing content.
  use Macaw.Component, name: "test.inline", kinds: [:content], inline: true
  alias Macaw.Component.Test.Spark

  @impl true
  def parameters, do: Spark.parameters()

  @impl true
  def declarations(_settings), do: Spark.declarations()

  @impl true
  def render(:content, assigns), do: Spark.render(assigns)
end

defmodule Macaw.Component.Test.Block do
  @moduledoc false
  # The same sparkline, not declared inline: the visual set still asks for its table.
  use Macaw.Component, name: "test.block", kinds: [:content]
  alias Macaw.Component.Test.Spark

  @impl true
  def parameters, do: Spark.parameters()

  @impl true
  def declarations(_settings), do: Spark.declarations()

  @impl true
  def render(:content, assigns), do: Spark.render(assigns)
end

defmodule Macaw.Component.Test.Honest.Strip do
  @moduledoc false
  # A contained component that draws binary segments (spec/02 §7.6): segments/1 answers
  # its drawing, and its socketless render carries the same drawing as base64 in its
  # stream element; its live render carries none, the runtime's to render.
  use Macaw.Component, name: "test.honest.strip", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def init(_settings, context), do: %{width: elem(context.size, 0)}
  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, {width, _height}), do: %{value | width: width}
  @impl true
  def bound(value, _name, _new), do: value

  @impl true
  def segments(%{width: width}),
    do:
      {"d#{width}",
       [{"axis", "d1", <<1, 2, 3>>}, {"marks", "d#{width}", ["w", [rem(width, 256)]]}]}

  @impl true
  def render(:content, %{drawn: :live, context: %{mode: :socketless}} = assigns),
    do: {:safe, ["<p>A strip</p>", stream(assigns.context.instance, segments(assigns.value))]}

  def render(:content, assigns), do: Kit.drawn_or(assigns, "<p>A strip</p>")

  # The stream element as macaw_live renders it (macaw_live 05 §9.1), every segment base64.
  def stream(instance, {token, segments}) do
    entries =
      for {key, t, bytes} <- segments,
          do:
            ~s(<i data-k="#{key}" data-t="#{t}" data-c="#{Base.encode64(IO.iodata_to_binary(bytes))}"></i>)

    ~s(<div data-mw-stream="#{instance}" data-mw-token="#{token}" hidden>#{entries}</div>)
  end
end

defmodule Macaw.Component.Test.Broken.Segments do
  @moduledoc false
  # A contained component whose segments/1 is broken as its "flaw" setting says: "shape"
  # answers no drawing, "impure" a new token each call, "token", "keys" and "bytes" a
  # drawing its socketless render doesn't carry, and "missing" a render with no stream
  # element. A value `%{answer: answer}` answers `answer`, to reach every malformed shape.
  use Macaw.Component, name: "test.broken.segments", kinds: [:content]
  alias Macaw.Component.Test.Honest.Strip

  @flaws ~w(shape impure token keys bytes missing)

  @impl true
  def parameters, do: %{"flaw" => %{type: :category, values: @flaws, default: "shape"}}

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def init(settings, _context), do: %{flaw: settings["flaw"]}
  @impl true
  def delivery(value, _slot, _delivery), do: value
  @impl true
  def size(value, _size), do: value
  @impl true
  def bound(value, _name, _new), do: value

  @drawing {"d2", [{"axis", "d1", "abc"}, {"marks", "d2", "def"}]}

  @impl true
  def segments(%{answer: answer}), do: answer
  def segments(%{flaw: "shape"}), do: [{"axis", "d1", "abc"}]
  def segments(%{flaw: "impure"}), do: {"d#{System.unique_integer([:positive])}", []}
  def segments(_value), do: @drawing

  @impl true
  def render(:content, %{context: %{mode: :socketless, instance: instance}} = assigns),
    do: {:safe, ["<p>Segments</p>", carried(assigns.value.flaw, instance)]}

  def render(:content, _assigns), do: {:safe, "<p>Segments</p>"}

  defp carried("missing", _instance), do: ""
  defp carried("impure", instance), do: Strip.stream(instance, segments(%{flaw: "impure"}))
  defp carried("token", instance), do: Strip.stream(instance, put_elem(@drawing, 0, "d9"))

  defp carried("keys", instance),
    do: Strip.stream(instance, {"d2", [{"marks", "d2", "def"}, {"axis", "d1", "abc"}]})

  defp carried("bytes", instance),
    do: Strip.stream(instance, {"d2", [{"axis", "d1", "abc"}, {"marks", "d3", "xyz"}]})

  defp carried(_flaw, instance), do: Strip.stream(instance, @drawing)
end

defmodule Macaw.Component.Test.Honest.Sorted do
  @moduledoc false
  # As Honest.Bound, but it orders its value fields by name (#73): its caption lists them
  # in one text node by name, and its columns by name with case folded, as a person reads.
  use Macaw.Component, name: "test.honest.sorted", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.Delivery

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{
         "points" => %{
           requires: %{"label" => %{type: :category}, "values" => %{type: :number, many: true}}
         }
       }}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    label = Context.field(ctx, "points", "label")
    values = Context.field(ctx, "points", "values")
    fields = [label | Enum.sort_by(values, &String.downcase/1)]
    rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

    Kit.drawn_or(assigns, Macaw.Component.Test.Sorted.table(values |> Enum.sort(), fields, rows))
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Broken.Sorted do
  @moduledoc false
  # As Honest.Sorted, but its label column reads the field "name" whatever the binding says.
  use Macaw.Component, name: "test.broken.sorted", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.Delivery

  @impl true
  def declarations(_settings),
    do:
      {:ok,
       slots: %{
         "points" => %{
           requires: %{"label" => %{type: :category}, "values" => %{type: :number, many: true}}
         }
       }}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    values = Context.field(ctx, "points", "values")
    fields = ["name" | Enum.sort_by(values, &String.downcase/1)]
    rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

    Kit.drawn_or(assigns, Macaw.Component.Test.Sorted.table(values |> Enum.sort(), fields, rows))
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Sorted do
  @moduledoc false
  # The table Honest.Sorted and Broken.Sorted draw: a caption naming the value fields in
  # one text node, a header per field, and a row of cells per row.
  alias Macaw.Data.Table

  def table(named, fields, rows) do
    ~s(<table><caption>Points: #{Enum.join(named, ", ")}</caption><thead><tr>) <>
      Enum.map_join(fields, "", &~s(<th scope="col">#{&1}</th>)) <>
      "</tr></thead><tbody>" <>
      Enum.map_join(rows, "", fn row ->
        "<tr>" <> Enum.map_join(fields, "", &"<td>#{Table.get(row, &1)}</td>") <> "</tr>"
      end) <> "</tbody></table>"
  end
end

defmodule Macaw.Component.Test.Rows do
  @moduledoc false
  # Two rows' buttons through Client.row_event/2, as a table of many rows renders them.
  alias Macaw.Component.Client

  def buttons(events) do
    IO.iodata_to_binary(
      for {host, i} <- [{"api", 1}, {"db <primary>", 2}] do
        [
          ~s(<li><button type="button"),
          Client.row_event(events, value: i, identity: %{"host" => host}),
          ~s(>Select ),
          Phoenix.HTML.Engine.html_escape(host),
          "</button></li>"
        ]
      end
    )
  end
end

defmodule Macaw.Component.Test.Honest.Rows do
  @moduledoc false
  # Content whose every row emits one declared event through Client.row_event/2 (#80).
  use Macaw.Component, name: "test.honest.rows", kinds: [:content]
  alias Macaw.Component.{Client, Context, Test.Kit}

  @impl true
  def declarations(_settings), do: {:ok, events: ["select"]}

  @impl true
  def render(:content, assigns) do
    ctx = assigns.context
    h = Context.heading(ctx, 0)

    Kit.drawn_or(
      assigns,
      ~s(<section id="#{Context.id(ctx, "hosts")}"><#{h}>Hosts</#{h}><ul>) <>
        Macaw.Component.Test.Rows.buttons(Client.events(ctx, "select")) <> "</ul></section>"
    )
  end
end

defmodule Macaw.Component.Test.Honest.Selecting do
  @moduledoc false
  # A pure table of a bound slot that draws the selection it is handed in its context: a
  # row that holds it selected, every other row muted while something is selected, and
  # every row as before while nothing is (spec/02 §2).
  use Macaw.Component, name: "test.honest.selecting", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.{Delivery, Table}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"points" => %{requires: %{"label" => %{type: :category}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    field = Context.field(ctx, "points", "label")
    rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

    Kit.drawn_or(
      assigns,
      ~s(<table><caption>Points</caption><thead><tr><th scope="col">#{field}</th></tr></thead><tbody>) <>
        Enum.map_join(rows, "", fn row ->
          "<tr#{state(ctx, row)}><td>#{Table.get(row, field)}</td></tr>"
        end) <> "</tbody></table>"
    )
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")

  defp state(%{selection: nil}, _row), do: ""

  defp state(ctx, row),
    do: if(Context.selected?(ctx, row), do: ~s( class="selected"), else: ~s( class="muted"))
end

defmodule Macaw.Component.Test.Broken.Selecting do
  @moduledoc false
  # Draws nothing once a row it shows holds the selection, so the :selection check finds it
  # only under a selection some row holds.
  use Macaw.Component, name: "test.broken.selecting", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.Delivery

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"points" => %{requires: %{"label" => %{type: :category}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    rows = deliveries |> Map.fetch!("points") |> Delivery.named_rows!()

    if Enum.any?(rows, &Context.selected?(ctx, &1)),
      do: {:safe, ""},
      else: Kit.drawn_or(assigns, "<p>Points</p>")
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Honest.Stat do
  @moduledoc false
  # A stat whose number format its placement prepares once (spec/02 §1.1): built from its
  # settings and the viewer's locale, a stable field, and built by render itself when no
  # host prepared it, so it renders the same either way.
  use Macaw.Component, name: "test.honest.stat", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @impl true
  def parameters,
    do: %{
      "places" => %{type: :number, values: [0, 1, 2, 3], default: 2},
      "label" => %{type: :text, default: "Total"}
    }

  @impl true
  def prepare(%{"places" => places}, %{preferences: %{locale: locale}}),
    do: {:ok, %{places: places, decimal: locale.decimal, thousands: locale.thousands}}

  @impl true
  def render(:content, %{settings: settings, context: ctx} = assigns) do
    format = assigns.prepared || prepared!(settings, ctx)
    Kit.drawn_or(assigns, ~s(<p>#{settings["label"]}: <data>#{number(1234.5, format)}</data></p>))
  end

  defp prepared!(settings, ctx) do
    {:ok, format} = prepare(settings, ctx)
    format
  end

  # The number at the format's places, its whole part grouped by thousands.
  def number(n, %{places: places, decimal: decimal, thousands: thousands}) do
    [whole | fraction] =
      n |> :erlang.float_to_binary(decimals: trunc(places)) |> String.split(".")

    grouped =
      whole
      |> String.to_charlist()
      |> Enum.reverse()
      |> Enum.chunk_every(3)
      |> Enum.map(&Enum.reverse/1)
      |> Enum.reverse()
      |> Enum.join(thousands)

    Enum.join([grouped | fraction], decimal)
  end
end

defmodule Macaw.Component.Test.Broken.Prepared do
  @moduledoc false
  # Honest, as Honest.Stat is, unless its "flaw" setting names a way prepare/2 or the render
  # given its data breaks the :prepared check (spec/04 §2).
  use Macaw.Component, name: "test.broken.prepared", kinds: [:content]
  alias Macaw.Component.Test.Kit

  @flaws ~w(none faults malformed bad_faults impure reads_size reads_now differs)
  def flaws, do: @flaws

  @impl true
  def parameters, do: %{"flaw" => %{type: :category, values: @flaws, default: "none"}}

  @impl true
  def prepare(%{"flaw" => "faults"}, _ctx), do: {:error, [{["flaw"], :unpreparable}]}
  def prepare(%{"flaw" => "malformed"}, _ctx), do: :prepared
  def prepare(%{"flaw" => "bad_faults"}, _ctx), do: {:error, [:unpreparable]}
  def prepare(%{"flaw" => "impure"}, _ctx), do: {:ok, System.unique_integer()}
  def prepare(%{"flaw" => "reads_size"}, ctx), do: {:ok, ctx.size}
  def prepare(%{"flaw" => "reads_now"}, ctx), do: {:ok, ctx.now}
  def prepare(%{"flaw" => _flaw}, ctx), do: {:ok, ctx.preferences.locale.decimal}

  @impl true
  def render(:content, %{settings: %{"flaw" => "differs"}, prepared: nil}), do: {:safe, ""}

  def render(:content, %{settings: %{"flaw" => "differs"}} = assigns),
    do: Kit.drawn_or(assigns, "<p>Prepared</p>")

  def render(:content, assigns), do: Kit.drawn_or(assigns, "<p>Prepared</p>")
end

defmodule Macaw.Component.Test.Keyed do
  @moduledoc false
  # A keyed render (spec/02 §1.2): a head, rows `{key, version, markup}` under a scope,
  # and a tail, flattening to the three in order.
  defstruct [:head, :rows, :tail, :scope]

  defimpl Phoenix.HTML.Safe do
    def to_iodata(%{head: head, rows: rows, tail: tail}),
      do: [head, Enum.map(rows, &elem(&1, 2)), tail]
  end

  # Each item's title, by either spelling.
  def titles(deliveries) do
    for row <- deliveries |> Map.fetch!("items") |> Macaw.Data.Delivery.named_rows!(),
        do: row["title"] || row[:title]
  end

  def row(title), do: ["<li>", Phoenix.HTML.Engine.html_escape(title), "</li>"]
end

defmodule Macaw.Component.Test.Honest.Keyed do
  @moduledoc false
  # A list answered as keyed rows (spec/02 §1.2), each versioned by its title, which is all
  # its markup reads beyond the scope; a row whose `{scope, version}` its host holds takes
  # the held markup and isn't drawn.
  use Macaw.Component, name: "test.honest.keyed", kinds: [:content]
  alias Macaw.Component.{Context, Test.Keyed, Test.Kit}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"items" => %{requires: %{"title" => %{type: :text}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: %{"items" => _}} = assigns) do
    scope = {ctx.instance}
    held = assigns.held || %{}
    h = Context.heading(ctx, 0)

    rows =
      for {title, i} <- Enum.with_index(Keyed.titles(assigns.deliveries)) do
        version = {"title", title}
        {i, version, Map.get_lazy(held, {scope, version}, fn -> Keyed.row(title) end)}
      end

    %Keyed{
      head: ~s(<section id="#{Context.id(ctx, "items")}"><#{h}>Items</#{h}><ul>),
      rows: rows,
      tail: "</ul></section>",
      scope: scope
    }
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end

defmodule Macaw.Component.Test.Broken.Held do
  @moduledoc false
  # Honest, as Honest.Keyed is, unless its "flaw" setting names a way a render given held
  # rows breaks the :held check (spec/04 §2): taking a held row under any scope, taking a
  # row whose version is nil, or dropping the rows it holds.
  use Macaw.Component, name: "test.broken.held", kinds: [:content]
  alias Macaw.Component.{Context, Test.Keyed, Test.Kit}

  @flaws ~w(none any_scope nil_version drops)
  def flaws, do: @flaws

  @impl true
  def parameters, do: %{"flaw" => %{type: :category, values: @flaws, default: "none"}}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"items" => %{requires: %{"title" => %{type: :text}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: %{"items" => _}} = assigns) do
    flaw = assigns.settings["flaw"]
    scope = {ctx.instance}
    held = assigns.held || %{}
    h = Context.heading(ctx, 0)

    rows =
      for {title, i} <- Enum.with_index(Keyed.titles(assigns.deliveries)) do
        version = if flaw == "nil_version", do: nil, else: {"title", title}
        {i, version, markup(flaw, held, scope, version, title)}
      end

    %Keyed{
      head: ~s(<section id="#{Context.id(ctx, "items")}"><#{h}>Items</#{h}><ul>),
      rows: rows,
      tail: "</ul></section>",
      scope: scope
    }
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")

  defp markup("any_scope", held, _scope, version, title) do
    case Enum.find(held, fn {{_scope, v}, _markup} -> v == version end) do
      {_key, markup} -> markup
      nil -> Keyed.row(title)
    end
  end

  defp markup("drops", held, scope, version, title),
    do: if(is_map_key(held, {scope, version}), do: [], else: Keyed.row(title))

  defp markup(_flaw, held, scope, version, title),
    do: Map.get_lazy(held, {scope, version}, fn -> Keyed.row(title) end)
end

defmodule Macaw.Component.Test.Honest.Colors do
  @moduledoc false
  # A bound list that colors each row by the page's colors in its context (#103): it writes
  # each row's key and the color the context declares for it, `none` where it declares none,
  # so a context without the fixture's colors, or with a renamed field's colors left
  # behind, draws otherwise.
  use Macaw.Component, name: "test.honest.colors", kinds: [:content]
  alias Macaw.Component.{Context, Test.Kit}
  alias Macaw.Data.{Delivery, Table}

  @impl true
  def declarations(_settings),
    do: {:ok, slots: %{"items" => %{requires: %{"key" => %{type: :category}}}}}

  @impl true
  def render(:content, %{drawn: :live, context: ctx, deliveries: deliveries} = assigns) do
    field = Context.field(ctx, "items", "key")
    rows = deliveries |> Map.fetch!("items") |> Delivery.named_rows!()

    Kit.drawn_or(
      assigns,
      "<ul>" <>
        Enum.map_join(rows, "", fn row ->
          key = Table.get(row, field)

          color =
            case Context.color(ctx, field, key) do
              {:ok, {:color, name}} -> name
              _none -> "none"
            end

          "<li>#{key}: #{color}</li>"
        end) <> "</ul>"
    )
  end

  def render(:content, assigns), do: Kit.drawn_or(assigns, "")
end
