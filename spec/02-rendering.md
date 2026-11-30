# 02 — Rendering {#rendering}

How a component renders: with what (§1, §2), in which modes (§3), to which rules (§4, §5), in which drawn state (§6), and, for a `:contained` component, from what value (§7). The client-side protocols every adopter shares, and the module that implements them for hooks, are §8.

## 1. The assigns {#components-assigns}

`render(kind, assigns)` receives a map with these atom keys, built by `Macaw.Component.Assigns.new/1`, which refuses a missing key or one it doesn't know (`{:error, faults}`); `prepared` and `held` may be left out, and are then `nil`:

| Key | Value |
|---|---|
| `context` | the `%Macaw.Component.Context{}` it renders in (§2) |
| `settings` | its validated settings, bound parameters at their current values (01 §1.1) |
| `declarations` | its `%Macaw.Component.Declarations{}` for those settings |
| `drawn` | its drawn state (§6) |
| `deliveries` | for a `:pure` component, the latest `Macaw.Data.Delivery` of each bound slot, by slot name; a slot not delivered yet is absent |
| `value` | for a `:contained` component, its value (§7); `nil` for a pure one |
| `prepared` | what its placement prepared, `prepare/2`'s data (below); `nil` for a component without `prepare/2` |
| `held` | the rows its host already holds, a map `%{{scope, version} => iodata}` (§1.2), or `nil`; anything else is `{[:held], :bad_value}` |

A HEEx render reads them as `@context`, `@settings` and so on. Nothing else reaches a component: not the viewer, not another component, not the page.

```test:assigns-keys
assigns are built from the eight keys, a missing or unknown key is a fault, prepared and held may be left out and are then nil, held is nil or a map, and a pure component's value is nil
```

### 1.1 Prepared data {#components-prepared}

A component whose render builds the same thing from its settings every time (a number format, a scale's ticks, a compiled pattern) builds it once per placement instead (#89, for macaw#411), in the optional callback `prepare(settings, context) :: {:ok, data} | {:error, faults}` (01 §1):

- **The host runs it once per placement, at validation**, with the settings the render receives and the placement's context, and keeps its data beside the placement's other render data; every render of the placement receives it as `prepared`. On a page the core does this when it validates a cell. **`Macaw.Component.prepare/3`** reaches it: `{:ok, nil}` for a component without `prepare/2`, so `prepared` is `nil` and every component without one renders as before; `{:ok, data}` for `{:ok, data}`; the component's own `{:error, faults}`, faults by path, which a host reports as the placement's faults, as it reports `declarations/2`'s; and `{:error, [{[], {:bad_prepare, answer}}]}` for an answer of neither shape, or faults that are no `{path, reason}` pairs with a list for a path.
- **It is pure, and reads only what holds for the placement's life**: the settings and the context's stable fields, `Context.stable_fields/0` (`instance`, `root_font_size`, `heading_level`, `theme`, `preferences`, the locale among them, `bindings` and `schemas`). It never reads `mode`, `size`, `measured`, `ratio`, `motion`, `now`, `link` or `selection`, which change from render to render, nor a clock. So its data is valid for the placement's life: **the host runs it again when the settings or a stable field change** (a bound parameter's new value, the viewer's locale), and for nothing else.
- **A render given `prepared: nil` builds the data itself** and renders the same, so a host that hasn't prepared (a test, an adopter's plain LiveView building assigns by hand) still gets the component's render. The data is the component's own term, read only by its render; no host looks inside it.

The kit's `:prepared` check (04 §2) holds a component to all three.

```test:prepare-dispatch
prepare/3 answers {:ok, nil} for a component without prepare/2, the data of one with it, its own faults as given, and a bad_prepare fault for an answer of another shape or faults that are no pairs
```

```test:prepared-render
a component without prepare/2 renders unchanged, its prepared nil; one with it receives what it prepared, and renders the same given nil; stable_fields/0 is the fields that hold for a placement's life
```

### 1.2 Held rows {#components-held}

A render that draws many rows can answer them as **keyed parts** (#93, for macaw#465), as macaw's built-in table does (its spec/05 §6.1): a struct implementing `Phoenix.HTML.Safe` whose `rows` are `[{key, version, markup}]` in the order drawn, beside its other parts, and whose `scope` is what every row's markup reads besides its own version. Flattened, it is the render's bytes. **Equal `{scope, version}` means equal markup**, a property the component holds for its own render, and a `nil` version marks markup never to be reused. A runtime that places rows by key keeps a row's markup by `{scope, version}`.

- **The host hands back what it holds** as the `held` assign: a map from `{scope, version}` to the markup it holds for that row, built from the rows it already placed and any it shares between renders, or `nil`. It is a value, never a callback, so the render stays a pure function of its assigns. The host reads a render only by that shape, never by its module.
- **A render may take a held row in place of drawing it**: for a row whose `{scope, version}` is in `held`, with its own scope and a version other than `nil`, it answers the held markup and doesn't draw the row. It still answers every row's key and version, and draws every other row. An entry under another scope, or for a `nil` version, it ignores.
- **A render given `held: nil` draws every row and answers the same bytes**, so a host that holds nothing (a test, an adopter building assigns by hand) gets the same render. A component that ignores `held` conforms.

The kit's `:held` check (04 §2) holds a render to the last two.

```test:held-assign
held is nil when left out, kept as given when a map, and any other value a bad_value fault
```

## 2. The context {#components-context}

`%Macaw.Component.Context{}`, built by `Macaw.Component.Context.new/1` from a keyword list or a map, every fault at once (or by `Context.validated/1` from parts a host already judged, below):

| Field | Value | Default |
|---|---|---|
| `mode` | one of the four modes (§3) | required |
| `instance` | the instance's id ([macaw_compose 01](https://github.com/dcoai/macaw/blob/main/spec/01-vocabulary.md#vocab-structure)), a non-empty string of letters, digits, `-` and `_` | required |
| `size` | `{width, height}` in CSS pixels, positive numbers: the measured container, or the placement's declared size until the first measurement | required |
| `measured` | whether `size` was measured | `false` |
| `ratio` | the display's pixel ratio, how many device pixels a CSS pixel holds where the instance is shown, a positive number (§8.5) | `1` |
| `root_font_size` | the root font size in CSS pixels, a positive number | `16` |
| `heading_level` | the level of the component's own top headings, 1 to 6 | `2` |
| `theme` | a `%Macaw.Layers.Theme{}` | `Macaw.Layers.Theme.default()` |
| `preferences` | `%{zone, units, shortcuts, locale}`: a time zone name, one of `Macaw.Format.Quantity.systems/0`, which page shortcuts are on with their keys, and the viewer's locale, a `%Macaw.Data.Format.Locale{}` | `%{zone: "Etc/UTC", units: :as_posted, shortcuts: %{}, locale: Macaw.Data.Format.Locale.english()}` |
| `motion` | the viewer's motion preference, `:full` or `:reduce`, `Context.motions/0` | `:full` |
| `now` | the holder's now, a `DateTime`, which events carry as their time | required |
| `bindings` | the cell's resolved bindings, `%{slot => %{role => field \| [field, …]}}`: slot and role names and fields are non-empty strings, a `many` role's fields a non-empty list | `%{}` |
| `schemas` | each bound slot's schema, `%{slot => %Macaw.Data.Schema{}}`: the schema its source describes | `%{}` |
| `link` | the host's link builder (§8.4): `nil`, or a function of one argument from an event to the `href` it would give; a component reads it only through `Client.link/3` | `nil` |
| `selection` | the selection the host hands the cell, `nil \| [%{fields: [field, …], value: value}, …]`: one entry per field of the identity, in name order, each with the cell's fields that are that field through the surface's links and the value | `nil` |
| `colors` | the colors the page or design declares for a field's values, `%{field => %{value => color}}`, each color a color value (`Macaw.Layers.Color`) | `%{}` |

- **The host computes it.** On a page, the core computes each instance's context; elsewhere (a visualize chart in a plain LiveView, a test) the adopter builds one. The component never knows which ([macaw_compose 05 §7](https://github.com/dcoai/macaw/blob/main/spec/05-components.md#components-libraries)).
- **`now` is never a clock read** by the component: a Macaw surface supplies its own clock, which tests and replays control. A standalone holder may default its now to the wall clock, injectably ([macaw_data 01 §8.1](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event-rules)).
- **`Context.heading(context, depth)`** is the heading element for a heading `depth` levels below the component's top (`0` for its top), `"h<level + depth>"`, never past `"h6"`, so a component never hard-codes a level.
- **The binding arrives in the context.** The host computes `bindings` from the cell's binding of each slot, resolved by `Macaw.Component.Slot.resolve/3` (01 §1.3): an unbound `window` role holds the window field it reads, and an unbound optional role is absent, so a component never repeats the defaulting rule. A bad binding is a fault at its path under `[:bindings]`. **`Context.field(context, slot, role)`** answers the field bound to a role, the list of fields for a `many` role, or `nil` for a slot or role not bound. The rows keep the source's names; the component reads them by the bound field. This keeps §1 true: the binding reaches a component inside its context, and a contained component's `init/2` receives it too.
- **The schema arrives in the context too.** The host puts each bound slot's described schema in `schemas` (on a page, the core, from the description the static pass checked the binding against), so a component heads a field in the schema's words: **`Context.label(context, slot, field)`** is the field's `label`, else its name; **`Context.unit(context, slot, field)`** its `unit` (a UCUM code), else `nil`. A slot without a schema, or a field its schema lacks, answers the name and `nil`, so a component never needs the schema to draw. A bad `schemas` is a fault under `[:schemas]`.
- **The pixel ratio and the motion preference** (#54, for [macaw_frame 01 §9](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-contract-needs)) are the viewer's display and choice, which only the client knows:
  - **`ratio`** comes from a hook's size report (§8.5), `1` until one carries it, and in every render without a client (socketless, neutral, print, a test). A component that counts device pixels (a chart's drawn reduction, a crosshair's columns) multiplies a CSS width by it, and so do its budget and its reducer, handed the context (01 §1.4). A ratio that is no positive number is `{[:ratio], :not_positive}`; bounding it (a chart's `[1, 4]`) is the reader's.
  - **`motion`** is `:reduce` when the viewer asks for less motion: the page's preference state, else the browser's `prefers-reduced-motion`, which the host resolves. Under `:reduce` a value that eases on the server draws each target at once (§7.4); motion the browser plays is stopped there by the component's own `prefers-reduced-motion` rules. Another value is `{[:motion], {:unknown_motion, motion}}`.
  - **A change of either is a change of the context `init/2` was built from:** the host initializes a contained value again from the value it replaces (§7.1), so a value keeps its state and eases on from where it stands when motion returns to `:full`, and renders a pure component again.
- **The locale is the viewer's choice** (#64, for macaw#323), as the unit system is ([macaw_format 01 §3](https://github.com/dcoai/macaw_format/blob/main/spec/01-format.md#format-locale)): the host hands it in beside `units`, never a component's setting or config, and a component that writes a number, a currency or a date's names passes it to `Macaw.Data.Format` as `locale:`, so the viewer reads their own separators, symbols and names. Preferences that leave `locale` out carry `Macaw.Data.Format.Locale.english()`, so a host that chooses none, and a component that ignores it, see no change. A `locale` that is no `Locale` is `{[:preferences, :locale], :not_a_locale}`.
- **The selection arrives in the context** (#83, for [macaw spec/03 §1.7](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-later)): a `:pure` component has no transition to be handed it through, so the host puts the standard `selection` in its context, in the shape a `:contained` cell is handed it through `bound/3` ([macaw_frame 05 §7.1](https://github.com/dcoai/macaw_frame/blob/main/spec/05-data-and-state.md#data-selection)): one entry per field of the identity, in name order, each with the cell's identity fields that are that field through the surface's links, the field itself among them, and the value. The core fills it for each `:pure` cell whose slots' sources declare identity fields, and renders it again when the selection changes.
  - **`nil` is the default** and means nothing selected, so every context built without it is the value it was, and a component that ignores it draws unchanged.
  - **`Context.new/1` judges it** in its one pass: `nil`, or a non-empty list of maps of exactly `fields`, a non-empty list of non-empty strings, and `value`, a scalar (any term but `nil`, a list or a map that is no struct). Anything else is `{[:selection], :not_a_selection}`.
  - **`Context.selected?(context, row)`** answers whether a row holds the selection, so no component re-implements the match: for every entry, one of its fields holds the entry's value (`==`), read by either spelling as `Macaw.Data.Table.get/2` reads it. A row matches an entry by any of its fields, so a linked field holds it as the canonical one does, and a composite identity needs every entry to match. With no selection no row holds it. A component showing the selection draws a row that holds it `:selected` and every other `:muted`; one holding none draws as before.
- **`Context.id(context, local)`** is an element id unique to the instance, `"<instance>-<local>"`, `local` a non-empty string of letters, digits, `-` and `_`, else `ArgumentError`: the local part is the component's own literal, so a wrong one is the component's bug, an invariant the raises allowlist names and the kit's `:ids` check finds (#33); so two instances never share an id and an id is stable across renders (§5).
- **`Context.new/1` does only the work its given fields need** (#79). A host builds a context for every cell on every render, so the cost is paid per cell. It walks what it is given once, judging each given field once as it puts it in, and evaluates `Theme.default()` only for a valid context given no theme. A keyword list that repeats a key is judged by its last value, the one the context keeps. Its faults are the same whatever the order, and whether it is given a keyword list or a map.
- **`Context.validated/1` builds a context from parts the host already judged** (#86, for macaw#409), without judging them again. It trusts its caller: given a keyword list or a map of fields `new/1` would keep, the four required among them, it answers the context `new/1` answers for them, its defaults filled in the same way, and checks nothing. A host whose own validation already judged a cell's parts (on a page the core, which checks each cell's bindings and schemas once and stores them) builds each render's context with it, so no render pays for that judgment again. Everything else goes through `new/1`, which keeps its full judgment; the conformance kit builds its contexts with `new/1`. A field outside `Context.fields/0` is a programming error in the caller.

```test:context-new
a context defaults its font size, level, theme and preferences; every bad field is a fault at once; an unknown field is a fault
```

```test:context-new-cost
Context.new/1 given a theme never evaluates Theme.default/0 and costs a bounded count of reductions; a keyword list or a map, in any order and with a key repeated, answers the faults of the values it keeps
```

```test:context-validated
for valid parts, in any order, as a keyword list or a map, with a key repeated, Context.validated/1 answers the context Context.new/1 answers, its defaults filled the same way
```

```test:context-validated-cost
Context.validated/1 given a cell's bindings and schemas costs a bounded count of reductions, under a third of Context.new/1's for the same parts
```

```test:context-bindings
bindings default to %{}, carry each slot's resolved role-to-field map, and a bad slot, role or field is a fault at its path under bindings; field/3 answers a role's field, a many role's list, or nil
```

```test:context-schemas
schemas default to %{} and carry each slot's schema; label/3 answers a field's label or its name, unit/3 its unit or nil, also for a slot or field without one; a bad schemas map, slot name or schema is a fault at its path under schemas
```

**The colors a page declares arrive in the context** (#101, for [macaw spec/06](https://github.com/dcoai/macaw/blob/main/spec/06-pages.md) and [macaw_frame 02 §7.3](https://github.com/dcoai/macaw_frame/blob/main/spec/02-document.md)). Data holds no color ([macaw_data 01 §1.7](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema-colors)), so the color a page wants for a field's values, a team's or a platform's, is the page's or the design's to declare, and the host hands it to every cell in `colors`:
- **`%{}` is the default**, and a component that ignores it draws unchanged. It is a stable field (§1): a change prepares the placement again.
- **`Context.new/1` judges it** in its one pass: a field that is not a non-empty string is `{[:colors, field], :bad_name}`, a field's values that are no map `{[:colors, field], :not_a_map}`, and a color that is no color value, a string among them, `{[:colors, field, value], :not_a_color}`.
- **`Context.color(context, field, value)`** answers `{:ok, color}` or `:error`, so every component looks a value up alike: the field by either spelling, the value by the term it is, an atom also by its spelling, as a table reads a category back.
- **Precedence is the reader's,** and every reader applies the same: the mapping's color, then the value's `status` role, then its position in the series. A Frame and its Legend therefore show a value in one color.

```test:context-colors
colors default to %{} and carry the page's colors; color/3 finds a value's color by either spelling of the field and an atom value by its spelling, :error for an undeclared one; a bad field, a field's values that are no map and a non-color, a string among them, are faults at their paths under colors, every one at once; validated/1 keeps them
```

```test:context-locale
preferences carry Locale.english() when they leave the locale out, keep a locale given, and a locale that is no Locale is a fault at preferences.locale
```

```test:context-ratio-motion
ratio defaults to 1 and motion to :full; a ratio that is no positive number and a motion other than the two are faults at their keys; motions/0 is the two
```

```test:context-selection
selection defaults to nil, so a context built without it is the value it was; one given is kept; anything but nil or a non-empty list of entries of a non-empty list of non-empty field names and a scalar is a fault at selection
```

```test:context-selected
selected?/2 matches a row by any of an entry's fields, read by either spelling; a composite identity needs every entry to match; with no selection no row is selected
```

```test:context-helpers
heading/2 counts from the context's level and stops at h6; id/2 prefixes the instance and refuses a bad local part
```

## 3. Rendering modes {#web-modes}

The modes and each mode's rules are `macaw_component`'s (macaw_compose#137): a component renders socketless, neutral and print without a page. Choosing a page's mode is the core's and `macaw_live`'s.

| Mode | Use | Notes |
|---|---|---|
| live | a connected LiveView | hooks attached; a visual may draw marks on a canvas |
| socketless | bots, black holes, no JS, the first render | complete HTML and SVG, never canvas; native behaviors only; the first render from the deliveries |
| neutral | base renders for records, before any delivery ([macaw_compose 08](https://github.com/dcoai/macaw/blob/main/spec/08-records.md#records-content)); print | as socketless, with no hooks, scripts, tokens, live regions or per-viewer markup |
| print | print and PDF output | as neutral, in the print theme and the automatic print layer, laid out in the print box |

`Macaw.Component.Mode.all/0` is the four in this order. `allows?(mode, feature)` answers whether a mode allows a feature, from this table:

| Feature | live | socketless | neutral | print |
|---|---|---|---|---|
| `:canvas` | yes | no | no | no |
| `:hooks` (`phx-hook`) | yes | yes | no | no |
| `:scripts` (a static `<script src>` from `'self'`) | yes | yes | no | no |
| `:tokens` (drawn tokens, [macaw_data 01 §8.1](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event-rules); CSRF tokens) | yes | yes | no | no |
| `:live_regions` | yes | yes | no | no |
| `:per_viewer` (markup that differs by viewer) | yes | yes | no | no |
| `:events` (the event wire, `phx-click` and `phx-value-*`, §8.3) | yes | yes | no | no |

A socketless render keeps its hooks and its event wire because it is also the first render of a live page: the hooks attach, and the wire works, when the socket connects, and both do nothing until then. The mode and the feature are `Mode.allows?/2`'s contract, stated as guards: an unknown one fails as any wrong call does (`FunctionClauseError`), a programming error, not data (#33).

```test:modes-table
all/0 is the four modes in order and allows?/2 answers the table for every mode and feature, raising for an unknown one
```

## 4. Kinds' output rules {#components-kind-rules}

Each kind (01 §2) carries rules its output is checked against by the kit (04 §2):
- **`:navigation`** renders a `<nav>` named by `aria-label` or `aria-labelledby`, whose links are `<a href>`. A menu is a **disclosure navigation**: buttons with `aria-expanded` and `aria-controls`, nested lists, `aria-current="page"`; never `role="menu"`.
- **`:control`** renders real form controls (`<button>`, `<input>`, `<select>`, `<textarea>`), each named.
- **`:container`** renders an accessible pattern, one of: a tab list (`role="tablist"` of `role="tab"` elements with `aria-controls` naming `role="tabpanel"` elements); a disclosure (`<details>` with a `<summary>`, or a button with `aria-expanded` and `aria-controls`); a dialog (`<dialog>`, or `role="dialog"` with `aria-modal` and a name). Its panes are the markup its host hands it in `@settings["panes"]`, each a safe value; making them surfaces, rendering them lazily and computing what depends on them are the core's ([macaw_compose 05 §5](https://github.com/dcoai/macaw/blob/main/spec/05-components.md#components-containers)).
- **`:content`** carries the rules every component does (§5) and no rule of its own.

```test:kind-rules
each kind's rules are checked on its output: a labeled nav of links, named real controls, one of the container patterns, and role=menu refused
```

## 5. Rendering rules {#components-rendering}

- **Server first, complete without a socket.** Native HTML wherever it gives behavior: `<details>`, `popover`, `<dialog>`. (dcotek_web.md C3.)
- **Size by container queries, never by viewport,** so one component works in any region ([macaw_compose 10](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-responsive)). A component that lays out on the server (a chart computing scales and ticks) reads the **size and root font size** in its context. Until the first measurement, it lays out at the size its placement declares.
- **Colors by the theme's rules** ([macaw_layers 04](https://github.com/dcoai/macaw_layers/blob/main/spec/04-themes.md#themes-rules)): drawing colors from roles, as `var(--mw-…)` properties or the theme's classes; **data colors** as typed content **with a cue**: an element carrying a literal color says which non-color cue it carries, `data-mw-cue` one of `glyph`, `dash`, `pattern`, `label` or `position`, so color is never the only signal. Literal colors are refused otherwise, under the `:roles` profile every Macaw page validates against.
- **Headings at the level given by context,** through `Context.heading/2`, never hard-coded ([macaw_compose 10 §4](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-a11y)).
- **Names and states.** Every control and image is named; states are exposed (`aria-pressed`, `aria-expanded`, `aria-current`, `aria-busy`) with their legal values; every `aria-labelledby`, `aria-describedby` and `aria-controls` names an element of the render.
- **Keyboard.** No positive `tabindex`. **A composite widget is one tab stop** with arrows inside (charts, grids, trees, tab sets, list boxes, toolbars). Key handling is focus-scoped unless declared as a page shortcut (01 §1.6).
- **Element ids** come from `Context.id/2`: unique within the render, the same for the same assigns, derived from content structure (a section's position, an item's declared identity), never from a counter or a clock, so attention aggregates across builds (dcotek_web.md C3).
- **Links and navigation as events or host link helpers.** A component never navigates by itself; its placement maps events to actions ([macaw_compose 06](https://github.com/dcoai/macaw/blob/main/spec/06-pages.md#pages-actions)).
- **Announcements are requested, never owned.** A component never renders a live region (01 §1.6).
- **Styles and loads by the delivery rule** ([macaw_compose 10 §1](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-csp)): no `style` attribute, no `<style>` element, no inline script, no `on…` attribute, no `javascript:` URL, and nothing loaded from another origin (every `src`, `srcset`, `poster`, `action` and SVG `href` same-origin; a link's `href` may go anywhere, since following it is navigation, not a load). A component's part is to declare what the rule needs (01 §1.8) and to give every first render a static form.
- **Each mode's rules** are §3's: canvas only in live mode, complete SVG and HTML otherwise, no hooks, scripts, tokens or live regions in neutral and print.
- **The budget holds in every mode** (macaw_compose#29). Each slot's budget (01 §1.4) is evaluated at **that mode's size**, never the viewer's window: socketless, neutral and the first live render at the size the placement declares, since no measurement exists yet; live, after the first measurement, at the measured container; print at the print box. The host ceiling applies in every mode, and no mode hands a component unbudgeted rows.
- **Every drawn state has a static render** (§6), so neutral and print show it without hooks.

These are checked by the kit (04 §2), each rule a check.

```test:rendering-rules-checked
the kit finds each rule broken by a render that breaks it, and nothing in a render that keeps them all
```

### 5.1 Phrasing content {#components-rendering-inline}

A component that declares `inline: true` (01 §1) renders **phrasing content** (#67): it sits inside a line of text, a sentence, a table cell or a stat, as macaw_frame's Sparkline does, so its render must not break that line or add to the page's keyboard path. A data table and a tab stop would do both: inside a paragraph the HTML parser closes the paragraph at a `<table>`'s start tag, and a tab stop on an image that is read, not operated, adds a stop with nothing to operate to every line holding one. In every mode, an inline component's render holds:
- **An accessible name carrying the summary.** Its drawing is a named `role="img"` element whose description, an `aria-describedby` naming an element of the render or an SVG `<desc>`, is the summary of its data: what a reader is told in place of a table. A visually hidden `<span>` serves.
- **No interactive descendants:** no tab stop and no interactive content, so nothing in it takes focus or a click: no `<a href>`, `<button>`, `<input>` (but a hidden one), `<select>`, `<textarea>`, `<details>`, `<summary>`, `<label>`, `<iframe>`, `<embed>`, `<audio controls>` or `<video controls>`, `<img usemap>`, no element with a `tabindex` or `contenteditable`, and no element with a widget `role` (`button`, `link`, `checkbox`, `radio`, `switch`, `tab`, `menuitem`, `option`, `slider`, `spinbutton`, `textbox`, `searchbox`, `combobox`, `scrollbar`, `gridcell`, `treeitem`).
- **No block elements:** every HTML element is phrasing content (`<span>`, `<svg>`, `<img>`, `<b>`, `<em>`, `<time>`, `<data>`, `<abbr>` and the rest of HTML's phrasing elements), and an element inside an `<svg>` or a `<math>` is that element's own. So a `<div>`, a `<p>`, a `<table>`, a list or a heading is refused, and an inline component writes its drawn states' notices in a `<span>`, where `Macaw.Component.Drawn.render/2` writes a `<p>`.

A component that doesn't declare it renders flow content and keeps the rules above unchanged: a visual still has its table and its one tab stop. The visual check set checks both (04 §4).

```test:inline-phrasing
an inline component's render passes the visual set with its summary and no table or tab stop; a tab stop, an interactive descendant or a block element in it is a finding in every mode, naming the element
```

```test:inline-block-unchanged
a component that doesn't declare inline still needs its table and its one tab stop
```

## 6. Drawn states {#components-states}

**Every component is always in exactly one drawn state:** `crashed`, `down`, `invalid`, `loading`, `no_data`, `stale`, `capped` or `live`, in that precedence. `capped` says the rows drawn are fewer than the data: the source capped them, the runtime reduced them, or the component drew fewer than it was handed. `stale` says the rows are an answer the source could not refresh: its fact is the delivery's `served.stale` ([macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-delivery)), which the host reads to pick the state. Each has a theme role, a glyph and words, and is never blank. (visualize.md C3.)

`Macaw.Component.Drawn`:
- `all/0` is the eight in precedence order. `pick(states)` is the one of highest precedence among a list, `:live` for `[]`: a host with a slot loading and another stale shows `loading`, and a component that draws fewer rows than it was handed picks `capped` over its assigned `live`.
- `role/1` is the state's theme role ([macaw_layers 04](https://github.com/dcoai/macaw_layers/blob/main/spec/04-themes.md)): `crashed` and `down` `:bad`, `invalid` and `stale` `:warning`, `loading` and `capped` `:info`, `no_data` `:neutral`, and `live` `nil`. `glyph/1` is that role's cue glyph (`Macaw.Layers.Theme.cue/1`), `nil` for `live`.
- `words/1` is the state's words: "Couldn't be drawn", "Source unavailable", "Invalid settings", "Loading", "No data", "Out of date", "Showing part of the data", and `nil` for `live`.
- `render(state, context)` is a static notice for a state other than `live`, which a component may draw as its own: `<p class="mw-drawn mw-drawn-<state>" data-mw-drawn="<state>">`, a glyph element with the role's class and `aria-hidden="true"`, then the words. It is not a live region, so it holds in every mode. `render(:live, context)` is empty.
- **The notices' stylesheet** ships in the package: `Drawn.stylesheet_path/0`, `priv/static/macaw_component/drawn.css`, served by the host as the rest of `priv/static` (§8.2) at `Drawn.stylesheet_url/0`, `"/macaw_component/drawn.css"`, and linked from the page. It has a rule for every class `render/2` emits: the notice (its edge in its role's color), each state, the glyph, each role's color, and each glyph's shape. Every color is a theme custom property ([macaw_layers 04 §6](https://github.com/dcoai/macaw_layers/blob/main/spec/04-themes.md#themes-delivery)) with the default theme's value as its fallback, so a notice draws in the theme it sits under. In forced-colors mode the glyph keeps the system's text color. It has no `url(` and no `@import`, so it holds under the strict policy as it is.

How a host computes the state from deliveries and faults (a delivery's `capped` and `reduced_by`, its age against the source's continuity, a crashed process) is the host's.

```test:drawn-states
all/0 is the eight in precedence order and pick/1 the highest of a list, an unknown state a wrong call; every state but live has a role, a glyph and words; the static notice is never blank and is not a live region
```

```test:drawn-stylesheet
the stylesheet is at its path in the package and served at its url; it has a rule for every class a notice of every state emits; every color in it is a theme property; it has no url( and no @import
```

## 7. The contained value {#components-contained}

**A `:contained` component, one with server work, is a pure value with transitions** (macaw_compose#22, R6):

```
init(settings, context)          → value
delivery(value, slot, delivery)  → value
size(value, size)                → value
bound(value, name, new)          → value      # a bound parameter or state source changed
render(kind, assigns)            → markup     # assigns.value is the value
```

- **The value is pure.** Equal inputs give equal values; a transition does no I/O, reads no clock and starts no process. Server work (a scene's simulation, a layout that takes time) is what the value computes, and its host decides where that runs.
- **The process around the value is the host's:** under Macaw, `macaw_live`'s contained cell, heap-limited and restarted with a backoff, shown as `crashed` meanwhile; in an adopter's own host, whatever it uses (a LiveView's assigns, a test). The value never knows which. (visualize.md C13; dcotek_web.md C13.)
- **The dispatch functions** `Macaw.Component.init/3`, `delivery/4`, `size/3` and `bound/4` call a contained component's transitions, refusing a `:pure` component with `ArgumentError`: the core calls them only on a module `contained?/1` holds for, so another is the caller's bug, an invariant the raises allowlist names (#33).
- **Optional callbacks beside the four** (#54): initializing again from the value replaced (§7.1), ticks (§7.2), requests (§7.3), the easing clock (§7.4) and the drawing's segments (§7.6). Their dispatch functions refuse a `:pure` component as the four do, and answer for a component without the callback as §7.1–§7.3 say, so a component that has none is contained as before.

```test:contained-transitions
a contained component's value moves through init, delivery, size and bound, and the dispatch functions refuse a pure component
```

### 7.1 Initialized again {#components-contained-reinit}

**A host initializes a contained value again when what `init/2` built it from changes:** a setting no binding carries, a bound slot's schema (a new version), the context's `ratio` or `motion` (§2), or the component in the cell. The value it replaces may hold what still holds after the change (a warm layout, a cache, the drawing to show until the first delivery), so the component is handed it (as visualize's `init` with `from:`):

- **`init(settings, context, from)`**, an optional callback, answers the new value, given `from`, the value it replaces. It is a transition like the others: pure, `from` an input. The component judges what in `from` still holds; a `from` it doesn't recognize, such as another component's value after a swap, starts it cold.
- **`Macaw.Component.init(module, settings, context, from)`** calls `init/3` when the component has it, and `init/2` otherwise, so a component without it starts cold and draws at its first delivery.
- The host then drives the value as after `init/2`: each held delivery, each bound value, the size.

```test:contained-reinit
init/4 hands a component's init/3 the value it replaces, and calls init/2 for a component without it; equal inputs give equal values; a pure component is refused
```

### 7.2 Ticks {#components-contained-ticks}

**A value that changes with time steps itself, on ticks its host gives it** (a force simulation settling, a scene's playback; [macaw_live 02 §2.1](https://github.com/dcoai/macaw_live/blob/main/spec/02-contained-cells.md#live-cells-ticks)). Two optional callbacks, a pair:

- **`tick_interval(value)`** answers the milliseconds until the value wants its next step, a positive integer, or `nil` when it wants none (a simulation that has settled). The pace is the value's, read after each change, so a value stops ticking by itself and starts again when a transition unsettles it.
- **`tick(value, ms)`** answers the value one step on, at `ms`, the host's monotonic milliseconds. **`ms` is given, never read:** the value reads no clock, and equal values ticked at equal `ms` are equal.
- **They come as a pair.** A component with one and not the other is never ticked, and the kit finds it (04 §2).
- **The dispatch functions:** `Macaw.Component.tick_interval(module, value)` answers `{:ok, nil}` for a component without both callbacks, `{:ok, ms}` for a positive integer or `nil`, and `{:error, {:bad_tick_interval, answer}}` otherwise. `Macaw.Component.tick(module, value, ms)` calls `tick/2`, and for a component without both answers the value as given: it has no step to take.
- **The timer is the host's:** the floor on the interval (16 ms under `macaw_live`), the one pending tick that a value slower than its pace gets, never a queue, and ticking only while connected. A socketless, neutral or print render never ticks: it draws the value its transitions reached.

```test:contained-ticks
tick_interval/2 answers a ticking value's interval, nil once it settles and for a component without both callbacks, and a bad interval is an error; tick/3 steps the value at the given ms, equal values at equal ms equal, and answers the value as given for a component without both; a pure component is refused
```

### 7.3 Requests {#components-contained-requests}

**A hook asks its contained value what only the value knows** (the Frame's keyboard `key`, `arm` and `disarm`, [macaw_frame 01 §9](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-contract-needs)), so a hook's arrays are computed when it asks, never written into every drawing:

- **A request** is `{name, payload}`: `name` one of the component's declared `requests` (01 §1.9), `payload` the hook's, as it arrived. A host passes on only a declared name; the payload is untrusted input that the value reads, and a payload it can't read is answered as such, as a value, never a raise.
- **`request(value, request)`**, an optional callback, answers `{answer, value}`: what the host sends back to the hook, as terms, and the value after the request (arming moves it; a keyboard move may only answer).
- **`Macaw.Component.request(module, value, request)`** answers `{:ok, {answer, value}}`, `{:error, :no_request}` for a component without `request/2`, and `{:error, {:bad_request, answer}}` for an answer that is no pair.
- **A host applies requests** after a batch's deliveries, bound values and size, and before its tick, in the order they came. The transport, a hook's `"mw-request"` and the host's `"mw:answer"`, is §8.5's, carried by the client module's `request` and `onAnswer`.

```test:contained-requests
request/3 hands a component's request/2 the name and payload and answers its answer and value; a component without request/2 is no_request, an answer that is no pair a bad_request; a pure component is refused
```

### 7.4 The easing clock {#components-contained-easing}

**A value that eases on the server** (a domain moving to a delivery's extent, mark values moving to new data) needs to know when a transition happened, and a transition reads no clock. So a host that ticks gives the value its clock:

- **`clock(value, ms)`**, an optional callback, answers the value holding `ms`, the host's monotonic milliseconds. A host that ticks (§7.2) calls it **before each batch's inputs**, with the batch's `ms`, so every transition of the batch that draws knows the time it draws at. It is an input like the others: pure, equal values at equal `ms` equal.
- **The ease is the value's.** A transition that sets a new target starts an ease at the clock's `ms` and draws its first frame; `tick_interval/1` answers while it eases, and each `tick(value, ms)` draws the frame at that `ms`; at the ease's end the value draws its target and answers `nil`.
- **A value given no clock eases nothing.** A host that never ticks never gives it (a socketless, neutral or print render, a test, an adopter's host without ticks), and the value's transitions draw their targets at once: motion degrades to none, never to a frame frozen partway. A value whose clock is behind (a host that stopped ticking) is the host's bug, so a host gives the clock only while it ticks.
- **`clock/2` needs the tick pair:** without it nothing would ever move the ease on, so the kit finds a component with `clock/2` and without both tick callbacks (04 §2).
- **`Macaw.Component.clock(module, value, ms)`** calls `clock/2`, and for a component without it, or without both tick callbacks, answers the value as given.

The transitions keep their arguments: a clock argument to each would change four callbacks every contained component implements, and the context reaches a value at `init` alone. The clock rides beside the ticks instead, which a moving value asks for anyway. **Under reduced motion** (`motion: :reduce`, §2) a value eases with a duration of `0`: each transition draws its target at once, as with no clock, and keeps its ease's state, so initialized again under `:full` (§7.1) it eases on from where it stands.

```test:contained-reduced-motion
a value initialized under motion :reduce draws a delivery's target at once though it has the clock, and answers no interval; initialized again under :full from it, it keeps its state and eases to the next delivery's target
```

```test:contained-easing
a value given the clock eases to a delivery's target from the clock's ms, draws each tick's frame at its ms and answers an interval while it eases, then draws the target and answers nil; equal values at equal ms are equal; given no clock it draws the target at once; clock/3 answers the value as given for a component without clock/2 or the tick pair
```

### 7.5 The crossing, and no render projection {#components-contained-crossing}

**`render/2` reads the whole value; the contract has no projection of it** (#54's option, decided by measurement in #55). A host that holds the value in another process than the one that renders (`macaw_live`'s contained cell) copies it there on each change ([macaw_live 07 §5](https://github.com/dcoai/macaw_live/blob/main/spec/07-performance.md#live-perf-boundary)). `scripts/crossing.exs` measures the copy of a value holding the scene data of 2,500 drawn items (each item's geometry, class, label, identity and rendered segment, a hit index and keyboard points), built in one process and sent to another, the median of 9 runs (OTP 29):

| The value's scene | Flat size | Reductions, both sides | Copy |
|---|---|---|---|
| items as terms | 250,576 words | 1,073 | 0.9–1.3 ms |
| segments as binaries apart | 263,799 words | 1,276 | 1.1–1.3 ms |
| items as one binary too | 94,815 words | 270–285 | 0.5–0.65 ms |

**About 1% of `macaw_live`'s 100 ms move budget**, under the 10% that would call for a projection. So there is no `render_value/1`: it would buy a millisecond for a second shape of every value and a kit check that rendering the projection equals rendering the value. Reductions understate a copy, which the runtime counts as a few reductions whatever its size, so the decision is made on the milliseconds.

- **Keep what the render reads compact.** The binary form is also what meets `macaw_live`'s flat-size bound for its reference grid (100,000 words).
- **At 50,000 items** the same value copies in 47–59 ms (30 ms as a binary), half the budget. A component drawing that many keeps its drawing as binaries and its scene reduced to what it draws (a line's pixel columns), and `macaw_frame`'s gates hold it to `macaw_live`'s bound. Should they fail with that applied, the projection is proposed then, as an optional callback.

```test:contained-crossing
a contained value of 2,500 items' scene data reaches another process whole, and render reads it from assigns as given; held as binaries, its segments cross at a flat size that does not grow with their bytes
```

### 7.6 The drawing's segments {#components-contained-segments}

**A contained value that draws binary records hands them to its runtime raw** (#70; [macaw_live 05 §9.1](https://github.com/dcoai/macaw_live/blob/main/spec/05-client.md#live-client-stream-seam)). A canvas drawing is binary, and markup carries text, so as base64 a live update pays a third more bytes, an encode and a decode. A runtime with a socket streams the bytes as binary frames instead, and reads them through the contract, so a component never depends on its runtime (macaw_compose 00 goal 6):

- **`segments(value)`**, an optional callback of a `:contained` component, answers `{token, [{key, token, iodata}]}`: the drawing's token (a drawing token, [macaw_data 01 §8.1](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event-rules)) and its segments in drawing order, each the segment's key, the token of the drawing it last changed in, and its bytes, raw. Every token and key is a string of 1 to 255 bytes, and every key appears once.
- **An unchanged segment keeps its token,** so a key and token a page already holds are the same bytes. A component never reuses a token for other bytes of one key.
- **It is pure, and costs no more than the render it shadows:** it reads the segments the value already holds, as its render does, and encodes nothing. It is an answer, not a transition, so the value is unchanged.
- **`Macaw.Component.segments(module, value)`** answers `{:ok, {token, segments}}`, `:none` for a component without `segments/1`, and `{:error, {:segments, faults}}` for an answer that is no drawing, every fault at once by path: a token or key that is no string of 1 to 255 bytes (`{[:token], _}`, `{[:segments, i, :key | :token], _}`), bytes that are no iodata (`{[:segments, i, :bytes], {:type, :iodata}}`), a key twice (`{[:segments, i], {:duplicate_key, key}}`), an entry that is no triple (`{[:segments, i], {:type, :segment}}`) or an answer of another shape (`{[], {:type, :drawing}}`). It refuses a `:pure` component as the transitions do.
- **The markup carries the same drawing.** A socketless render, the first render of a live page, carries the drawing whole, so the page is complete without a socket: one stream element for its instance, `<div data-mw-stream="<instance>" data-mw-token="<token>" hidden>`, holding one `<i data-k="<key>" data-t="<token>" data-c="<base64>">` per segment in drawing order, its bytes as padded standard base64. A live render carries none: under `macaw_live` the runtime renders the cell's stream element after the component's render and decides each segment's carrier. Neutral and print renders carry no drawing token (§3), so none either.
- **The kit holds the two together** (04 §2, `:contained`): a component exporting `segments/1` answers a drawing, the same for equal values, and each kind's socketless render carries exactly that drawing in its stream element.

```test:contained-segments
segments/2 answers a component's drawing, :none for a contained component without segments/1, and every fault of a malformed answer at once: a token or key that is no string of 1 to 255 bytes, a key twice, bytes that are no iodata, an entry that is no triple and an answer of another shape; a pure component is refused
```

```test:contained-segments-kit
a component whose segments/1 matches its socketless render's stream element passes; a malformed or impure answer, a render without the stream element, or one carrying another token, other keys or other bytes, is a contained finding that formats as a line
```

## 8. The client protocols {#components-client}

Two things on the client are **found, not created per component**, so a component behaves the same on a Macaw page and off one, and two standalone components, or one beside a Macaw surface, share them ([macaw_compose 10 §4, §6](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-a11y)). Their fixed names are `Macaw.Component.Client`'s:
- **the announcer:** `announcer_ids/0` is `%{polite: "mw-announcer-polite", assertive: "mw-announcer-assertive"}`. The first hook to mount on a page without them creates the two regions at the end of the body; every later one reuses them. A hook requests an announcement by dispatching `announce_event/0`, `"macaw:announce"`, on its element, bubbling, with detail `{name, text, politeness}`; a server request is an event carrying 01 §1.6's request;
- **the client bus:** `bus_name/0` is `"MacawBus"`, the property of `window` it lives under. A hook publishes and subscribes only to the `local` keys its component declares, domain values only, never pixels; nothing on it reaches the server.

```test:client-names
the announcer's ids, the announce event's name and the bus's name are the fixed values every adopter uses
```

### 8.1 What a component declares, on the client {#components-client-attributes}

The client learns a component's names **from its declarations, rendered**, never from a list of its own (macaw#142). `Client.attributes(declarations)` is two data attributes, each a JSON list of strings:
- **`data-mw-announces`** (`announces_attribute/0`): the `announces` names, in declared order;
- **`data-mw-local`** (`local_attribute/0`): the `local` keys, sorted.

Both are always present, `[]` when nothing is declared, so a component that declares nothing has nothing accepted. A component puts them on the element its hook is attached to, or on an ancestor of it within the component: `<div phx-hook="Cards" {Client.attributes(@declarations)}>`. The client reads them from the **nearest** element carrying them, the hook's element or an ancestor, at each request, so declarations that follow settings are read as rendered. JSON is this attribute's encoding at the edge; the declarations themselves are terms (macaw#188).

**A hook that emits events** (§8.3) also needs its instance and its event names. `Client.attributes(declarations, context)` is `attributes/1`'s two, then:
- **`data-mw-instance`** (`instance_attribute/0`): the context's instance id;
- **`data-mw-events`** (`events_attribute/0`): the `events` names, in declared order, a JSON list;
- **`data-mw-requests`** (`requests_attribute/0`): the `requests` names (01 §1.9), in declared order, a JSON list, which the client module's `request` and `onAnswer` read (§8.5).

`attributes/1` stays as it is, for a hook that only announces or uses the bus.

```test:client-attributes
the attributes are rendered from the declarations: exactly the declared announcement names and local keys, escaped and read back, and empty lists when nothing is declared; attributes/2 adds the context's instance, the declared events and the declared requests, each in order
```

### 8.2 The shared client module {#components-client-module}

The package ships **one ES module implementing both for hooks**, `Client.module_path/0`, `priv/static/macaw_component/client.js`: no build step, no import of anything, no third-party code (macaw#142). `priv` is among the package's files.
- **Served** from `'self'` by the host, as the rest of `priv/static`:

  ```elixir
  plug Plug.Static, at: "/", from: {:macaw_component, "priv/static"}, only: ~w(macaw_component)
  ```

- **Imported** by a hook from `Client.module_url/0`, `"/macaw_component/client.js"`: `import { announce, bus, emit, request, onAnswer, reportSize } from "/macaw_component/client.js"` (01 §1.8). A page holds one instance of it however many hooks import it.

**Its exports:**
- **`findAnnouncer()`** answers `{polite, assertive}`, the two regions, found by their ids. On a page without them, the first call creates them at the end of the body (`aria-live` of their politeness, `aria-atomic="true"`, visually hidden through the CSSOM, never a `style` attribute, §5) and becomes **their announcer**: it alone listens for the announce event. Where the regions were found, their creator announces (`macaw_live`, or the hook that made them), so a page has one queue.
- **`announce(el, {name, text, politeness})`** finds the announcer and dispatches the announce event on `el`, bubbling. The announcer:
  - **drops** a request whose `name` the component doesn't declare in `announces` (by §8.1's attribute nearest the event's target), whose `text` is empty, or whose `politeness` is neither `"polite"` nor `"assertive"`, `"polite"` when absent; as `Announcement.new/2` refuses on the server (01 §1.6);
  - **queues** each politeness's requests on its own region, and **merges** a request whose name is already waiting: the newer text replaces the older, in the older's place;
  - **rate-limits** each region to one announcement per `names.intervalMs`, 500 ms: an idle region is written at once, and the next waits out the interval. The same words twice in a row are written with a trailing no-break space, so a screen reader reads the repeat.
- **`bus()`** answers `window.MacawBus`, created by the first call on a page without one (`macaw_live` provides it when present). It is two functions, the protocol any bus under that name keeps:
  - **`publish(el, key, value)`** hands `value`, as given, to every subscriber of `key`, the publisher's own included, as `callback(value, el)`, so a hook skips its own echo by the source;
  - **`subscribe(el, key, callback)`** answers the function that unsubscribes;
  - each **refuses** a key `el`'s component doesn't declare in `local` (§8.1) by throwing an `Error` naming it, and nothing is delivered then: an undeclared key is the hook's bug, surfaced where it is made.
- **`emit(hook, name, {value, identity})`** sends an event the hook works out in the browser, such as a brush's range, on §8.3's wire: `hook.pushEvent("mw-event", {mw: json})`, where `json` is the payload a rendered `Client.event/3` carries, `{"instance", "name"}` with `"value"` and `"identity"` when given. The instance and the declared events are read from the nearest element carrying `attributes/2`'s attributes (§8.1). A `Date` is written as its ISO 8601 spelling in UTC (`toISOString`), as `Client.event/3` writes a `DateTime`. It **refuses** a name the component doesn't declare in `events`, and an element with no instance, by throwing an `Error` naming it; nothing is sent then.
- **`request`, `onAnswer`, `pixelRatio` and `reportSize`**, a hook's requests and size reports (§8.5).
- **`names`**, the fixed names above and §8.5's, frozen, the ones `Macaw.Component.Client` answers.

**Values pass through uninspected** (macaw#188). The bus checks keys, never values: a `local` key's type is its domain type (01 §1.5), and how a value of a local type is written on the client (a time as epoch milliseconds, a window as a pair) is **that component's adapter**, agreed between the components sharing the key's name. The bus neither encodes nor validates it.

```test:client-module
the module is at its path in the package's priv/static, served at its url, holds each fixed name, exports emit, imports nothing, and refuses undeclared names, keys and events
```

```test:client-package
the package's files include priv, so the module ships on Hex
```

**Gap:** the module's behavior in a browser (finding and creating the regions, queuing, merging, rate-limiting, dropping, the bus's delivery and refusals, `emit`'s payload and refusals, and §8.5's requests, answers and size reports) is **untested** until the example app's keyboard and axe-core CI exists ([macaw_compose 10 §4](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-a11y)). The tests here read the module as text: its place, its names and the presence of its refusals.

### 8.3 The event wire {#components-client-events}

**An event travels from the browser to the host as one LiveView event, the same for every component** (#39, [macaw_compose 03 §1.6](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-wire)), so a host writes one `handle_event/3` for a whole surface, and a component renders it the same on a Macaw page and off one. An event whose value is known when the component renders needs no hook and no asset; one whose value the browser works out is sent by a hook through the client module's `emit` (§8.2), on the same wire.
- **`Client.event(context, name, opts)`** answers the attributes that make an element emit the event, a list of `{name, value}` pairs for HEEx to splice into the tag: `<button type="button" {Client.event(@context, "sort", value: "p50")}>`.
  - **In `:live` and `:socketless`** (the `:events` feature, §3): `phx-click` is `event_name/0`, `"mw-event"`, and `phx-value-mw` (`event_attribute/0`) holds the event as JSON: `{"instance": id, "name": name}` with `"value"` and `"identity"` when given. `instance` is always the context's.
  - **In `:neutral` and `:print`** it answers `[]`, so the element is inert there.
  - **One JSON attribute, not a `phx-value-` per field,** because HTML lower-cases attribute names: a `phx-value-hostName` would arrive as `hostname`. JSON is its encoding at the edge, as for 8.1's attributes.
- **It is the wire's outbound edge: a component hands it terms, never JSON.** JSON is the wire's representation; it is written here and read back only by the host's inbound edge ([macaw_compose 03 §1.6](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-wire)), and no component spells a value for it.
  - **What it takes:** `value:` is a string, a number, a boolean, `nil`, a `DateTime`, a point `{lon, lat}`, a literal color (`%Macaw.Layers.Color{}`), or a list or a string-keyed map of these; `identity:` is a string-keyed map of strings, numbers, booleans, `nil` and `DateTime`s.
  - **The encoding rule,** one spelling for each type whose term JSON can't hold: a `DateTime` is written as its ISO 8601 spelling in UTC, shifted there from another zone, keeping its precision (`"2026-11-10T12:00:00Z"`); a point as the list `[lon, lat]`; a literal color as its CSS hex, `Color.to_css/1` (`"#ff000080"`). Every other value is written as JSON has it. A theme color (`{:color, name}` and the like) has no wire form: it is resolved before it is sent. `emit` (§8.2) writes a browser `Date` the same way, so one spelling crosses the wire whichever side sends.
- **A wrong call:** another struct, an atom, an empty or non-string name, or another option is the function's contract, a wrong call (`FunctionClauseError` or `ArgumentError`), as 00 §4 states.
- **Many rows, one event: `Client.events/2` and `Client.row_event/2`** (#80, for macaw#382's built-in table). A component that makes every row of a table or a list emit the same event, each row with its own value and identity, renders the same wire without building it whole per row:
  - **`Client.events(context, name)`** answers the render's builder, an opaque `Client.events()`. The instance and the name are the same for every row, so it encodes and HTML-escapes the payload's fixed part, `"instance"` and `"name"`, once. It takes the context and the name as `event/3` does. In `:neutral` and `:print` the builder is inert.
  - **`Client.row_event(events, value: v, identity: id)`** answers one row's attributes as iodata, to splice into a tag a component builds as iodata: `["<button type=\"button\"", Client.row_event(events, value: v, identity: id), ">"]`. `value:` and `identity:` are as `event/3` takes them, written by the same encoding rule. Either may be left out, and they may come in either order. An inert builder answers `[]` for every row without encoding it.
  - **The bytes are `event/3`'s.** A row's attributes are exactly `event/3`'s for the same context, name, value and identity once rendered with `Phoenix.HTML.attributes_escape/1`: a space, then `phx-click="mw-event"` and `phx-value-mw` holding the same JSON, escaped. The wire is one wire, and the host's inbound edge can't tell which form wrote it.
  - **Per row it does only the row's work.** Each row's value and identity are encoded with `JSON.encode_to_iodata!/2`, straight from the terms given, and escaped. No payload map, attribute list or binary of the whole is built, and no options are validated. Another option, or a value or identity outside the rule, is the same wrong call as for `event/3`, a `FunctionClauseError`. In HEEx, where markup is safe data, a component uses `event/3`.
  - **A scalar a row writes twice, encoded once: `Client.row_scalar/1`** (#91, for macaw#410). A component that makes a row's value its identity, as macaw's built-in table does (`value: v, identity: %{field => v}`), would have the same scalar encoded twice per row, and a `DateTime`'s UTC spelling is most of a row's cost. `Client.row_scalar(v)` encodes `v`, a string, a number, a boolean, `nil` or a `DateTime`, by the encoding rule an identity's values are written with, HTML-escapes it, and answers an opaque `Client.row_scalar()`. `row_event/2` takes the token wherever it takes that scalar, as `value:` and as a value of the `identity:` map, and splices its bytes in place of encoding the term, so the row's attributes are the bytes the term itself renders to. Anything else given to `row_scalar/1` is the wrong call an identity value outside the rule is, and so is a token anywhere else: nested in a value, or given to `event/3`. An inert builder answers `[]` whatever it is given, so in `:neutral` and `:print` a component may skip the call.
- **The kit checks it** (04 §2): `:modes` finds `phx-click` or a `phx-value-` attribute in neutral or print (`{:event_wire, element}`), and `:declarations` reads every rendered `phx-value-mw` in live and socketless, whether `event/3` or `row_event/2` wrote it: one that isn't such a JSON object is `{:bad_event_payload, text}`, a name the component doesn't declare `{:undeclared_event, name}`, and another instance than the context's `{:foreign_instance, id}`.

```test:client-events
event/3 answers phx-click mw-event and a JSON phx-value-mw in live and socketless, with the context's instance and the value and identity given, keeping names' case and a map's shape, a DateTime in value or identity written as its UTC ISO 8601 spelling from any zone, a point as [lon, lat] and a literal color as its CSS hex, and nothing in neutral and print; another struct, a theme color or an atom is a wrong call
```

```test:client-row-events
row_event/2 answers, for any value and identity, either left out and in either order, in every mode, the bytes event/3's attributes render to; events/2's builder serves every row of a render, is inert in neutral and print, and both refuse event/3's wrong calls
```

```test:client-row-events-cost
1,000 rows' attributes through row_event/2 cost a bounded count of reductions, under a third of event/3's rendered
```

```test:client-row-scalar
row_event/2 given row_scalar/1's token as value or as identity values, any of them, renders the bytes it renders for the terms, over generated scalars, DateTimes with and without microseconds among them, and either key order; row_scalar/1 refuses what isn't a scalar, and a token nested in a value or given to event/3 is a wrong call
```

```test:client-row-scalar-cost
1,000 rows whose value is their DateTime identity cost a bounded count of reductions by token, under two thirds of the term form's
```

```test:client-row-events-kit
the kit's declarations check passes a component whose rows emit a declared event through row_event/2, and finds an undeclared event or a foreign instance through it as through event/3
```

### 8.4 Event links {#components-client-links}

**A control works with no socket when the host can say where the event would lead** (#48, for [macaw_compose 03 §3](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-persistence)): a host that keeps state in the URL knows the URL a page would have after an event, and only it does, since it applies the event and writes the state. A component knows only the event it would emit.
- **The context carries the host's link builder,** `link` (§2): `nil`, or a function of one argument, handed `%{instance:, name:, value:, identity:}` (the event, as terms) and answering the `href` it would give, or `nil` for an event it has no link for. `Context.new/1` refuses any other `link` as `{[:link], :not_a_function}`. The core sets it in `:socketless` when the host persists state in the URL.
- **`Client.link(context, name, opts)`** answers that `href`: the builder's answer for the context's instance, the name, and `value:` and `identity:` as `event/3` takes them, **in `:socketless` alone**, and `nil` in every other mode or with no builder. A builder answering anything but a string or `nil` is a wrong call: it is the host's code, not data.
- **A component with a link renders the control as `<a href>`,** and with `nil` the control `event/3` makes. Link or button, and its markup, stay the component's; a component that never calls `link/3` is unchanged.
- **A link carries no event wire.** LiveView's click binding prevents the default only for `href="#"`, so a link with `phx-click` and a real `href` would both push the event and navigate. It needs none: once the socket connects the page renders `:live`, where `link/3` answers `nil` and the control is the button again, so a link is a socketless visit's and the first render's alone.
- **Nothing for the kit to check.** `:navigation` components render their own `<a href>` (§4), so an `href` can't be traced to `link/3`; `link/3` answering `nil` outside `:socketless` holds the rule by construction.

```test:client-links
link/3 answers the builder's href for the event's terms in socketless, and nil in live, neutral and print and with no builder; Context.new/1 refuses a link that isn't a function of one argument; a builder answering neither a string nor nil is a wrong call
```

### 8.5 Requests and size reports from a hook {#components-client-requests}

**A hook asks its contained value, and reports what it measured, through the client module** (#54, for [macaw_live 05 §7](https://github.com/dcoai/macaw_live/blob/main/spec/05-client.md#live-client-wire) and [macaw_frame 11 §5.6](https://github.com/dcoai/macaw_frame/blob/main/spec/11-accessibility.md#a11y-hook)), so every host reads one wire. The names are `Macaw.Component.Client`'s: `request_event/0`, `"mw-request"`; `answer_event/0`, `"mw:answer"`; `size_event/0`, `"macaw:size"`; and `requests_attribute/0`, `"data-mw-requests"` (§8.1).

- **`request(hook, name, payload)`** sends `hook.pushEvent("mw-request", {instance, name, payload})`, the instance read from the nearest `data-mw-instance` and `payload` as given, `null` when absent. It takes the hook, as `emit` does, since a hook alone can push. A name the component doesn't declare in `requests` (by the nearest `data-mw-requests`), and an element with no instance, throw an `Error` naming it; nothing is sent. The host reads the params as untrusted input and passes a declared name's request to the value's `request/2` (§7.3).
- **The answer:** the host pushes `"mw:answer"` with `{instance, name, answer}`, the value's answer as JSON has it. **`onAnswer(hook, name, callback)`** calls `callback(answer)` for each one whose instance is the hook's and whose name is `name`: LiveView hands a pushed event to every hook handling it, so the instance tells one hook's answers apart. It answers the function that stops listening. An undeclared name throws, as `request` does.
- **`reportSize(el, {width, height, ratio})`** dispatches `"macaw:size"` on `el`, bubbling, with detail `{width, height, ratio}`: the size the hook measured for its instance, in CSS pixels, and the display's pixel ratio, **`pixelRatio()`** when not given, `window.devicePixelRatio` where it is a positive finite number and `1` otherwise. A width, height or ratio that is no positive finite number throws a `TypeError`, and nothing is dispatched. The host takes the report for the instance of the nearest `data-mw-instance` in place of its own measurement of that instance, sets the context's `size`, `measured: true` and `ratio` (§2), and reads it as untrusted input.

```test:client-requests
the module exports request, onAnswer, pixelRatio and reportSize; request pushes mw-request with the instance, name and payload and refuses an undeclared request; onAnswer takes mw:answer for its instance and name and answers the function that stops; reportSize dispatches macaw:size bubbling with the ratio and refuses a size that is no positive number; the names are Client's
```

### 8.6 Observation's contract shape {#components-client-observation}

**What a viewer did with a component is observed, never what data they saw** ([macaw_compose 10 §5](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-observation)). This section is the contract's part of it (#54, for [macaw_frame 01 §9](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-contract-needs) and the keyboard's observations in [macaw_frame 11 §5.6](https://github.com/dcoai/macaw_frame/blob/main/spec/11-accessibility.md#a11y-hook)): what a component may declare it observes, and the names its observations carry. How a hook's report reaches the host's plan is §8.7's, and open.

- **A component declares what it can observe** in `observes` (01 §1.6): a subset of `Macaw.Component.observations/0`, the closed vocabulary `view`, `dwell`, `hover_item`, `focus_item`, `activate`, `select`, `brush`, `copy` and `scroll_into_view`, in that order. `Declarations.new/2` takes each as its atom or its spelling and keeps the vocabulary's atom, in declared order, each once. Anything else is `{:unknown_observation, item}` at `[:observes, i]`, and an `observes` that is no list is `{:not_a_list, other}` at `[:observes]`.
- **It is a configured declaration,** so it may follow settings, never data: the Frame declares `focus_item` with keyboard reach and `brush` when it brushes ([macaw_frame 01 §2.2](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-frame-declarations)). A page's observation plan, and the disclosure generated from it, are the union of its components' declarations, known when the page is validated (01 §1.2).
- **An observation's event name is its spelling,** `Atom.to_string/1` of its atom: `"view"`, `"hover_item"`, `"scroll_into_view"`. That name is the one a hook reports and the one its recorded event carries ([macaw_data 01 §8](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event)). A reported name is read by matching the vocabulary's spellings, as `Declarations.new/2` reads one, and no atom is made from it.
- **Observations are not events.** `observes` and `events` are separate lists. An observation is never declared in `events`, never travels on the event wire (§8.3) and never sets state through an action (01 §1.6). A component may emit an event named as an observation is (`"select"`, `"view"`) beside observing it, without a fault: the Frame's `view` observation is not its `"view"` event. An event changes what the page holds; an observation only reports.
- **Declaring is permission, not emission.** Nothing is observed unless the host enables it for the placement, so a component used without a host plan reports nothing (01 §1.6).

```test:client-observation-shape
observes takes each of observations/0 by atom or spelling and keeps the vocabulary's atoms in declared order, each once; anything else is unknown_observation at its index, and an observes that is no list is a fault; each observation's event name is its atom's spelling; an event named as an observation builds beside observing it
```

### 8.7 Observation's transport {#components-client-observation-transport}

<!-- surfex: deferred dco-tek/macaw/macaw#167: observation's transport is the web plans' -->

**How an observation travels from a hook to the host's plan is open** until [macaw#167](https://gitlab.conet.yarina.org/dco-tek/macaw/macaw/-/issues/167) settles it; [macaw_live 00 §4](https://github.com/dcoai/macaw_live/blob/main/spec/00-overview.md#live-overview-settles) leaves it open too. **Until then no hook reports an observation,** and components still declare theirs (§8.6), so a host's disclosure is right from the start. This is the fallback [macaw_frame 01 §9](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-contract-needs) specifies.

What the transport has to carry, from its consumers' drafts. None of it is the contract's yet, and none is built or tested here:
- **The enabled observations, rendered.** A hook reports only what the host enabled for its placement. `macaw_frame` writes them as `data-mw-observes`, a JSON list of spellings ([macaw_frame 10 §7.3](https://github.com/dcoai/macaw_frame/blob/main/spec/10-rendering.md#rendering-hooks-tooltip)); with none, its hook reports nothing.
- **The report.** `hover_item` and `focus_item` are reported on enter and leave, never on pointer motion, so raw movement never reaches the server. `macaw_frame` drafts the report as `{observation, phase, item, identity, token}`, `phase` `"enter"` or `"leave"`, and `item` and `identity` `null` for `view` and `dwell`.
- **The recorded form.** The host turns a report into a recorded event naming the item and its identity, never a row's values, at the holder's now. A hook measures no time, so a dwell's length is the holder's.
- **Its own path.** An observation never rides the event wire (§8.6). When macaw#167 settles the path, its `Macaw.Component.Client` names and the client module's export are specified here, with their test hints.
