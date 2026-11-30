# 04 — The conformance kit {#conformance}

## 1. One kit, two layers {#components-kit}

Every component runs **one kit**, `Macaw.Component.Conformance`: the contract of [01](01-contract.md) and the rules of [02](02-rendering.md) as checks, so a component author proves conformance by running it rather than by reading this spec. There is **one kit per contract** (the source kit in `macaw_data`, this one for components, the template and layer checks in `macaw`); adopters add checks as **check sets** (§4), never a kit of their own (macaw_compose#22, R19). It is shipped in `lib/`, so any component author runs it, the way `macaw_data`'s source kit works.

**Two layers**, as in the source kit ([macaw_data 01 §9](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-conformance)):
- `check(check, component, opts)` answers one check's **findings**, `{check, {where, what}}` terms, `[]` for a component that passes: `where` is the fixture's name and the kind and mode the render was made in (`nil` where none applies), and `what` the rule broken; `check(component, opts)` runs every check of `checks/0`, then those of each check set in `check_sets:`; `format/1` words a finding as a line a person reads.
- `use Macaw.Component.Conformance, component: …` inside a module that uses `ExUnit.Case` writes one test per check, in a `describe` block, failing with the findings. The kit references no ExUnit function itself (`describe`, `test` and `flunk` appear only in the code `use` writes), so it loads in production.
- `use` refuses a missing `component:`, an unknown option and an unknown check set at compile time.
- **The kit's misuse is a finding, never a raise** (#12, #32): `check/2` and `check/3` judge their arguments before anything renders, and answer every misuse as `{:kit, {{"options", nil, nil}, fault}}`, a fault by path: an unknown check, `{:enum, checks}` at `[:check]`; a module that isn't a component, `:not_a_component` at `[:component]`; an unknown option, `:unknown_key` at its key; a check set that isn't one, `{:enum, sets}` at `[:check_sets, i]`; fixtures that aren't a non-empty list, `{:type, {:list, :map}}` at `[:fixtures]`, a fixture that is no map, `{:type, :map}` at `[:fixtures, i]`, a key no fixture takes, `:unknown_key` at `[:fixtures, i, key]`; and bindings or a selection the context refuses, the context's faults under `[:fixtures, i]`. A test using the kit fails with every one named; `format/1` words it as `kit: path: words`.

**The kit reads renders as HTML** with `lazy_html`, an optional dependency (00 §2): the module is compiled only when `LazyHTML` is loaded.

**Options:**
- `fixtures:` the fixtures (§3), `[%{}]` by default: one, with no settings and no deliveries.
- `check_sets:` the check sets to run after the checks, `[]` by default.
- `theme:`, the theme the contexts carry, `Macaw.Layers.Theme.default()` by default; `size:`, `{640, 400}` by default; `now:`, the moment the check starts by default.

**How a check renders.** For each fixture, each kind and each mode, the kit builds a context (instance `"kit-a"`, heading level 2, the options' theme, size and now, and the fixture's bindings), validated settings, declarations and assigns (02 §1): a `:pure` component gets the fixture's deliveries; a `:contained` one gets the value of `init/2`, then `delivery/3` for each delivered slot, then `size/2`. It renders with `drawn: :live` (`:loading` when a slot the component declares has no delivery), and reads the result through `Phoenix.HTML.Safe.to_iodata/1`.

```test:kit-layers
an honest component passes every check; check/3 answers one check's findings and check/2 all of them; every finding formats as a line
```

```test:kit-use
use writes one test per check into a describe block, refuses a missing component and an unknown option at compile time; an unknown check, option or check set, a module that isn't a component, bad fixtures and bindings the context refuses are each a kit finding by path, all at once, never a raise
```

## 2. The checks {#components-kit-checks}

`checks/0` is these, in order, a doctest holding the list (#13):

| Check | Holds |
|---|---|
| `:declarations` | `parameters/1` answers `{:ok, _}`; each fixture's settings pass `settings/2`; `declarations/2` answers `{:ok, _}` for each; two calls with equal settings answer equal declarations; changing a bindable parameter changes no declaration (01 §1.1); `variables/2` answers `{:ok, _}` for each fixture's settings (`{:variables, faults}`), the same for equal settings (`:impure_variables`); every event a fixture names in `events:` is declared; every event wire a live or socketless render carries (02 §8.3) holds a JSON object of `instance`, `name` and optional `value` and `identity` (`{:bad_event_payload, text}`), names a declared event (`{:undeclared_event, name}`) and the context's instance (`{:foreign_instance, id}`); every `data-mw-instance` such a render carries is the context's instance (`{:foreign_instance, id}`), and every `data-mw-requests` a JSON list (`{:bad_requests_attribute, text}`) of declared requests (`{:undeclared_request, name}`, 02 §8.5) |
| `:kinds` | each declared kind renders, to its kind's rules (02 §4) |
| `:modes` | every mode renders something; no `<canvas>` outside live; no `phx-hook`, `<script>`, live region (`aria-live`, `role` `status`, `alert` or `log`), drawn token (`data-mw-token`), CSRF token or event wire (`phx-click`, a `phx-value-` attribute) in neutral or print (02 §3) |
| `:delivery` | no `style` attribute, `<style>`, inline `<script>`, `on…` attribute or `javascript:` URL; every `src`, `srcset`, `poster`, `action` and SVG `href` same-origin (02 §5) |
| `:headings` | the component's top headings are at the context's level, and rendering at level 3 moves every heading one level down, stopping at `h6` |
| `:names` | every `<img>` has `alt`; every `role="img"` and `<svg role="img">` is named; every button, link and form control is named (text, `aria-label`, `aria-labelledby`, `title`, or for a control a `<label>`); `aria-pressed`, `aria-expanded`, `aria-current` and `aria-busy` take their legal values; every `aria-labelledby`, `aria-describedby` and `aria-controls` names an element of the render |
| `:keyboard` | no positive `tabindex`; each composite widget (`role` `grid`, `tree`, `tablist`, `listbox`, `radiogroup` or `toolbar`, or a focusable `role="img"`) holds at most one tab stop, itself included; no `role="menu"` |
| `:colors` | every literal color in a presentation attribute (`fill`, `stroke`, `color`, `stop-color`, `flood-color`, `lighting-color`) is on an element whose `data-mw-cue` names its cue; `var(--mw-…)`, `currentColor`, `none`, `transparent` and `inherit` are not literals |
| `:ids` | ids are unique within a render, the same in two renders of one assigns, every one starts with the instance's id, and two instances' renders share none |
| `:drawn` | each of the eight drawn states, assigned in turn, renders in each mode with text a person reads (text content, or a named `role="img"`); never blank |
| `:budget` | `budget/4` and `reducer/4` answer `{:ok, _}` for each slot of each fixture in a context at `{320, 200}`, `{640, 400}` and `{1280, 800}`, each at ratio `1` and at ratio `2`, else `{:bad_budget, slot, size, answer}` or `{:bad_reducer, slot, size, answer}` (01 §1.4). A budget that falls from ratio `1` to `2` (`nil`, the host ceiling, the largest) is `{:budget_falls, slot, size, {at_1, at_2}}`, and a reducer's count that falls under the same name `{:reducer_falls, slot, size, {at_1, at_2}}`: a component counting device pixels asks more of a denser display, never less, and one reading only the size answers the same at both |
| `:order` | for each slot of each fixture, `Macaw.Component.order/3` answers `{:ok, order}` (01 §1.4); one that is no order, or whose role keys the slot's declarations refuse, is `{:bad_order, slot, answer}`. For a fixture that binds the slot, `Macaw.Component.resolve_order/4` of its bindings answers too, else `{:unresolved_order, slot, answer}`: a required role the fixture's binding lacks, so a fixture's `bindings` are resolved ones, a `window` role's field included. A fixture without bindings for the slot is not resolved |
| `:contained` | for a `:contained` component: `init`, `delivery` for each delivered slot, `size`, and `bound` for each bindable parameter and each bindable qualified parameter (01 §1.1) at its default, each answering a value that renders; equal inputs give equal values (`:impure_value`). Then the optional callbacks (02 §7.1–§7.4): a component with one tick callback and not the other is `{:unpaired_tick, missing}`, and one with `clock/2` without both is `{:unticked_clock, missing}`; `init/3` from the value renders and is pure (`:impure_init`); the value built again with the clock at `0` before its deliveries renders, its `tick_interval/1` answers a positive integer or `nil` (`{:bad_tick_interval, answer}`), and a tick at that interval renders and is pure (`:impure_tick`); every declared request is answered, with the fixture's payload for its name or `nil`, by a pair whose value renders (`{:unanswered_request, name}`, `{:bad_request, name, answer}`), equal for equal inputs (`{:impure_request, name}`). A component exporting `segments/1` (02 §7.6) answers a drawing (`{:bad_segments, faults}`), equal for equal values (`:impure_segments`), that each kind's socketless render carries in one stream element for its instance (`{:no_stream, kind}`, `{:streams, kind, n}`), its token, keys in order and each segment's token and bytes the same (`{:stream_token, rendered, answered}`, `{:stream_keys, rendered, answered}`, `{:stream_segment, key, field}`). A `:pure` component passes with no finding |
| `:context` | each fixture renders in live mode in every kind under a context of `ratio: 2`, under one of `motion: :reduce`, and under one whose preferences carry a German locale, `{:locale, :german}` (02 §2), with text a person reads (`{:blank_under, {field, value}}`) and the same twice (`{:unstable_under, {field, value}}`), a `:contained` component's value built in that context; and a `:contained` value initialized again into that context from the value built in the default one (02 §7.1), as a host does when either changes, renders and is equal for equal inputs (`{:impure_carry, {field, value}}`) |
| `:bindings` | for each fixture with bindings, each kind, in live mode: the component reads each slot's fields from the context's bindings (02 §2). The kit renders once as given, then again with the fields bound in one slot renamed to fresh tokens (`mwbound00`, `mwbound01`, …, numbered in field-name order and padded to one width, so the tokens sort as their fields do) in that slot's delivery (row-map keys by either spelling, or `names:` for tuple rows, and `types:`) and in the context's bindings, a `:contained` component's value rebuilt from the renamed deliveries. Each token is mapped back to its field in the second render's markup, so a component that labels a header or an axis by field name still passes, and drawn-token values are not compared. Each element's children are compared as a multiset, never by their order, so the check doesn't depend on how a component orders what it draws: one that orders its fields by name, however it compares names, still passes. The two must read the same, else `{:ignores_binding, slot}`. A delivery that can't be rebuilt with its fields renamed (a hand-built `%Delivery{}` `Delivery.new/2` refuses, or rows `Table.rows/1` refuses, its faults under `[:rows]`) is `{:unrenamable, slot, faults}`, its faults the delivery's, never a raise. The rebuilt delivery keeps `served`, with `stale`, unchanged, and the slot's schema, given, has the same fields renamed. A bound delivery that names a schema the fixture doesn't give, or gives another of, is `{:no_schema, slot}` or `{:schema_mismatch, slot, given, delivered}` (§3). A fixture without bindings is not probed |
| `:selection` | for a `:pure` component (02 §2), for each fixture and kind, in live mode: rendered under a context carrying a selection, the render has text a person reads (`{:blank_under, {:selection, selection}}`) and is the same twice (`{:unstable_under, {:selection, selection}}`); rendered under `selection: nil`, it is the render of a context built without the field (`{:changed_under, {:selection, nil}}`). The selection is the fixture's `selection` (§3), else one entry over the first field the fixture binds (slots and roles in name order) holding that field's value in its delivery's first row, a string, number or boolean, so a component that draws the selection is checked drawing a row selected; else one over the field `"mwselected"` no row holds. A component that draws the selection passes, and so does one that ignores it. A `:contained` component, handed the selection through `bound/3`, passes with no finding |
| `:prepared` | for a component with `prepare/2` (02 §1.1), for each fixture: `Macaw.Component.prepare/3` of its settings in its context answers `{:ok, data}` (`{:bad_prepare, faults}`), equal for equal inputs (`:impure_prepare`) and under a context changing any one field that doesn't hold for a placement's life, one of `mode`, `size`, `measured`, `ratio`, `motion`, `now`, `link` and `selection` (`{:prepare_reads, field}`), so its data reads only the settings and `Context.stable_fields/0`; and each kind, in live mode, renders the same given `prepared: nil` as given that data (`:prepared_differs`), so a render builds the data itself when no host prepared it. Every check renders with the data a host would hand it. A component without `prepare/2` passes with no finding |
| `:held` | for each fixture and kind, in live mode (02 §1.2): the render given held rows flattens to the bytes it answers given `held: nil` (`:held_differs`). The held rows are the render's own rows that have a version, all of them and every other one, each beside entries the render must ignore: those versions under a scope no render has, and its own scope with a `nil` version, each holding markup that shows if it is taken. A render that isn't keyed is handed such an entry alone. Every other check renders with `held: nil`. A component that ignores `held` passes |

**Findings name where and what failed** (`{:kinds, {{"fixture 1", :navigation, :live}, {:unnamed_nav, "nav(0)"}}}`, `{:delivery, {where, {:style_attribute, "p#kit-a-x"}}}`, `{:ids, {where, {:unstable, id}}}`), an element as its tag and its id or document position, so a finding reads without the render at hand. `format/1` words one as `check (fixture, kind, mode): what`.

**Isolation.** A check runs a component's callbacks in the caller's process: a raise is the test's failure, with its stacktrace, which is what a component author needs. A host isolates components by process; the kit does not.

```test:kit-checks
every check is failed by a component built to break it, with the finding that names the rule, and every check is passed by the honest components
```

```test:kit-order
a role-keyed order on declared single-field roles passes, resolved by a fixture's bindings or not bound at all; an undeclared or many role is bad_order naming the slot and the answer; a fixture's binding that lacks a required role in the order is unresolved_order, and it formats as a line
```

```test:kit-bindings
a component that reads its fields from the context's bindings passes the bindings check, whatever shape its rows take; one that hard-codes a field name is found ignoring the binding, naming the slot; a fixture without bindings is not probed; a contained component's value is rebuilt from the renamed deliveries
```

```test:kit-bindings-order
a component that orders more than ten bound fields by name, in one text node and with case folded across elements, passes the bindings check; one that reads a field by name whatever its binding still fails it
```

```test:kit-drawn-budget-contained
every drawn state is checked in every mode, a blank one is a finding; a bad budget is a finding per slot and size; a contained component's transitions are checked and must be pure
```

```test:kit-contained-callbacks
a contained component with tick/2 and no tick_interval/1, or the reverse, is unpaired_tick, and clock/2 without them unticked_clock; a bad interval, an impure tick or re-initialization, and a declared request answered by no pair or impurely are each a finding; a component with every optional callback, honest, passes
```

```test:kit-budget-ratio
a budget, or a reducer's count under the same name, that falls from ratio 1 to 2 is a budget finding per slot and size naming both answers; a component whose context-taking budget and reducer follow the ratio passes, as does one with only the size-only arities
```

```test:kit-reducer-variables
a slot's bad reducer is a budget finding per slot and size; variables that fault are a declarations finding naming them; a contained component's bindable qualified parameters are bound at their defaults; a document component with an honest reducer and variables passes every check
```

```test:kit-context
a component that renders nothing under reduced motion or under a German locale, or another render each time at ratio 2, is a context finding naming the field and value; a contained value carried impurely into the other context is impure_carry; a rendered data-mw-requests naming an undeclared request or a data-mw-instance of another instance is a declarations finding; the honest components pass
```

```test:kit-selection
a pure component that draws the selection and one that ignores it pass the selection check, under the fixture's selection or the one the kit makes; one that renders nothing under a selection is blank_under, another render each time unstable_under, and one rendering otherwise under selection nil changed_under, each naming the selection; a contained component passes; a fixture's bad selection is a kit finding at its path
```

```test:kit-prepared
a component that prepares honestly passes the prepared check, as does one without prepare/2; one whose prepare/2 answers no data is bad_prepare, one answering differently for equal inputs impure_prepare, one reading a field that changes from render to render prepare_reads naming it, and one that renders otherwise without its data prepared_differs; each formats as a line
```

```test:kit-held
a keyed render that takes its held rows passes the held check, as does one that isn't keyed; one that takes a held row under another scope, takes a row with a nil version, or drops the rows it holds is held_differs; the finding formats as a line
```

## 3. Fixtures {#components-kit-fixtures}

A component whose declarations depend on its settings ships **a fixture set**, one fixture for each distinct declaration shape (for visualize: one per mark, frame kind, backend and scene), and the kit runs over every one. A fixture is a map:
- `name`: how a finding names it, `"fixture <index>"` by default;
- `settings`: the settings, `%{}` by default;
- `deliveries`: a delivery per slot, `%{}` by default;
- `events`: the event names the fixture's interaction produces, checked as declared, `[]` by default;
- `bindings`: the cell's resolved bindings, in the shape of the context's `bindings` (02 §2), `%{}` by default. Every context the kit builds for the fixture carries them, so every check renders with them, and the `:bindings` check probes them.
- `schemas`: each slot's schema, a `%Macaw.Data.Schema{}` or the attrs `Schema.new/1` builds one from, `%{}` by default (#19). Every context the kit builds carries them as its `schemas`, so a component that reads a unit or a label through its context (02 §2) is checked as it draws, not in its fallback; a host always has them, since a surface's validation resolves them. Attrs that don't build a schema are a kit finding under `[:fixtures, i, :schemas, slot]`.

- `requests`: a payload per declared request name, `%{}` by default, which the `:contained` check asks each request with; a name without one is asked with `nil`.
- `colors`: the colors a page declares for a field's values, `%{field => %{value => color}}` (the context's `colors`, 02 §2, #103), `%{}` by default. Every context the kit builds for the fixture carries them, and a check that renames a slot's fields renames the colors' fields with them, so a component that colors a value by the page's colors is checked doing so. Colors the context refuses are kit findings under `[:fixtures, i, :colors | path]`.
- `selection`: the selection the `:selection` check renders under (§2), in the shape of the context's `selection` (02 §2), `nil` by default, when the kit makes one. Only that check's contexts carry it, so every other check renders with nothing selected, as a host does until something is; a selection the context refuses is a kit finding under `[:fixtures, i, :selection]`.

An unknown key, and a fixture that is no map, is a kit finding at its path (§1).

**A bound delivery's schema is given.** For each slot a fixture binds whose delivery names the schema it was produced under (`Delivery`'s `schema`, a version), the `:bindings` check finds `{:no_schema, slot}` when the fixture gives no schema for the slot, and `{:schema_mismatch, slot, given, delivered}` when the given schema's `Schema.version/1` is another, where `{fixture, nil, nil}`. Silently checking the fallback is how a component that needs its units went unchecked (frio#17). A delivery that names no schema is checked as it is.

**A renamed delivery names the renamed schema** (#66). Renaming a slot's fields changes its schema, and so its `Schema.version/1`. When the `:bindings` check renames a slot whose delivery names the given schema's version, the renamed delivery names the renamed schema's version, so a component that checks a delivery's version against its slot's schema, as macaw_frame's Frame does, reads the renamed pair as it reads the given one. A delivery that names another version, or none, keeps what it names.

```test:kit-fixtures
the kit runs every fixture and names a finding by its fixture; defaults fill a bare fixture, and an unknown key or a fixture that is no map is a kit finding at its path
```

```test:kit-schemas-version
a component that checks its delivery's schema version against its slot's schema passes the bindings check: the renamed delivery names the renamed schema's version; a delivery naming no version is renamed as it is
```

```test:kit-colors
a fixture's colors reach every context the kit builds, %{} by default, renamed with the fields by the bindings check, so a component coloring by them passes every check; colors the context refuses are a kit finding by path
```

```test:kit-schemas
a fixture's schemas, a struct or attrs, reach every context, so a component that needs its units is checked drawing them; a bound delivery naming a schema version with none given is no_schema, with another schema_mismatch; a delivery naming none is checked as it is; attrs that don't build are a kit finding by path
```

## 4. Check sets {#components-kit-sets}

A **check set** adds checks for a family of components. `check_sets/0` lists the sets, and `checks(set)` a set's checks, in order, `{:ok, checks}`; an unknown set is `{:error, [{[], {:enum, sets}}]}`. A set's checks run after `checks/0`'s, for each fixture, and their findings are shaped like any other's.

**The visual check set**, `:visual`, for components that draw data (visualize's visuals):

| Check | Holds |
|---|---|
| `:image` | the drawing is a `role="img"` element (an `<svg role="img">` or another element), named, with a description: an `aria-describedby` naming an element of the render, or an SVG `<desc>` |
| `:table` | a `<table>` beside it in the render, named by a `<caption>` or `aria-label`, whose header cells are `<th>` with `scope`. For an **inline** component (01 §1, 02 §5.1), which carries its data in the image's summary instead: no block element in the render, in any mode, each one `{:block_element, el}` |
| `:tab_stop` | the render holds exactly one tab stop in live mode. For an inline component: no interactive descendant, a tab stop or interactive content (02 §5.1), in any mode, each one `{:interactive, el}` |
| `:token` | the drawing carries `data-mw-token` in live and socketless mode; two renders of one assigns carry one token, and two fixtures with equal settings and different deliveries carry different ones (the drawn-token rule, [macaw_data 01 §8.1](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event-rules)). A fixture set with no such pair is `{:no_probe, :token}`: the set must give the check two deliveries to tell apart |
| `:svg` | socketless, neutral and print each render an `<svg>`, and no `<canvas>` |

**Adopters run it** in their own CI whenever `macaw_component` is present (visualize#946).

```test:kit-visual
the visual set finds a drawing without a role, name or description, no table or one without scoped headers, other than one tab stop, a token that doesn't follow the data, and a canvas outside live
```
