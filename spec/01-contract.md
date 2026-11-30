# 01 — The contract {#contract}

A **component** is a registered implementation of one public contract, `Macaw.Component`. Built-in and third-party components use the same contract ([macaw_compose 00](https://github.com/dcoai/macaw/blob/main/spec/00-overview.md#overview-goals) goal 8). Each declaration buys a composition effect (goal 1, rule 1): a proposed addition to the contract states which effect it enables, or it doesn't belong.

## 1. The behavior {#components-behavior}

A component is a module that uses `Macaw.Component`:

```elixir
defmodule MyApp.Cards do
  use Macaw.Component,
    name: "my_app.cards",
    kinds: [:navigation, :content],
    hooks: %{"Cards" => "priv/static/cards.js"},
    assets: ["priv/static/cards.css"]

  @impl true
  def parameters, do: %{"columns" => %{type: :number, default: 3, values: [1, 2, 3, 4]}}

  @impl true
  def declarations(settings) do
    {:ok, slots: %{"items" => %{requires: %{"title" => %{type: :text}}}},
          events: ["open"], reading: :scan}
  end

  @impl true
  def render(:navigation, assigns), do: ~H"<nav aria-label={@settings[\"label\"]}>…</nav>"
  def render(:content, assigns), do: ~H"<ul class=\"cards\">…</ul>"
end
```

**Two sorts of declaration** (macaw_compose#22, R2):
- **Static declarations** are the module's, the same for every use: its **name**, its **kinds** (§2), whether it renders **inline**, its **parameters** (§1.1), its **client hooks** and its **static assets** (§1.8). The registry and a host read them without calling the component with settings: kinds to place it, parameters to validate its settings, hooks and assets to serve and import them before any page exists.
- **Configured declarations** are everything else: the value of the pure function `declarations(settings)`, called with the component's validated settings when a document is validated ([macaw_compose 07](https://github.com/dcoai/macaw/blob/main/spec/07-documents.md#documents-validation-time)). A component whose behavior is fixed returns the same value for any settings; a component whose behavior is data computes it: a visualize visual's slots, events and state writes follow from its design.

**`use Macaw.Component`** takes `name:` and `kinds:`, both required, and `hooks:`, `assets:` and `inline:`, all optional, and nothing else; a missing or unknown option is refused at compile time with an `ArgumentError` naming it. It declares the behavior, defines `__component__/0`, which answers `%{name: name, kinds: kinds, hooks: hooks, assets: assets, inline: inline}`, and defines overridable defaults for the optional callbacks below. The values are checked when the module compiles:
- **`name`** is the component's name in documents: a string of lower-case words (`[a-z][a-z0-9_]*`) joined by dots, so a package prefixes its components' names with its own (`visualize.visual`). Names are matched by spelling; **no atom is ever made from one**.
- **`kinds`** is a non-empty list of distinct kinds (§2).
- **`hooks`** and **`assets`** are §1.8's.
- **`inline`** is `true` or `false`, `false` by default (#67): whether the component renders **phrasing content**, markup that sits inside a line of text (a sparkline in a sentence, a table cell or a stat), so a host may place it in prose. It is a static declaration, not a kind: a kind (§2) is what a cell is to its page and has its own render clause and output rules, while phrasing content is a content model any kind's output may have, and is the same for every use of the component. 02 §5.1 specifies what an inline component's render must be, and the visual check set asks it of an inline component in place of a table and a tab stop (04 §4). Anything but a boolean is refused at compile time.

**The callbacks:**

```elixir
@callback parameters() :: %{String.t() => Macaw.Data.Parameter.t()}
@callback declarations(settings :: %{String.t() => term()}) ::
            {:ok, keyword() | map()} | {:error, [fault]}
@callback render(kind, assigns :: map()) :: Phoenix.HTML.safe()      # any Phoenix.HTML.Safe value
@callback budget(slot :: String.t(), settings :: map(), size :: {number(), number()}) ::
            pos_integer() | nil                                       # optional, §1.4
@callback order(slot :: String.t(), settings :: map()) ::
            Macaw.Component.order()                                   # optional, §1.4
@callback reducer(slot :: String.t(), settings :: map(), size :: {number(), number()}) ::
            {String.t(), pos_integer()} | :none | nil                 # optional, §1.4
# optional beside them, reading the context's pixel ratio, §1.4:
@callback budget(slot, settings, size, Macaw.Component.Context.t()) :: pos_integer() | nil
@callback reducer(slot, settings, size, Macaw.Component.Context.t()) ::
            {String.t(), pos_integer()} | :none | nil
@callback variables(settings :: map()) ::
            {:ok, %{String.t() => Macaw.Data.Parameter.t()}} | {:error, [fault]}  # optional, §1.1
# a :contained component's transitions, §7 of 02:
@callback init(settings :: map(), Macaw.Component.Context.t()) :: value
@callback delivery(value, slot :: String.t(), Macaw.Data.Delivery.t()) :: value
@callback size(value, {number(), number()}) :: value
@callback bound(value, name :: String.t(), new :: term()) :: value
# optional beside them, 02 §7.1–§7.4:
@callback init(settings :: map(), Macaw.Component.Context.t(), from :: value) :: value
@callback tick_interval(value) :: pos_integer() | nil
@callback tick(value, ms :: integer()) :: value
@callback clock(value, ms :: integer()) :: value
@callback request(value, {name :: String.t(), payload :: term()}) :: {answer :: term(), value}
# optional beside them, 02 §7.6:
@callback segments(value) :: {token :: String.t(), [{key :: String.t(), token :: String.t(), iodata()}]}
# optional for any component, 02 §1.1:
@callback prepare(settings :: map(), Macaw.Component.Context.t()) :: {:ok, term()} | {:error, [fault]}
```

- **`parameters/0`** defaults to `%{}`, and **`declarations/1`** to `{:ok, []}`; `budget/3`, `budget/4`, `order/2`, `reducer/3`, `reducer/4`, `variables/1`, `prepare/2` and the transitions are optional callbacks with no default.
- **A `:contained` component may add** `init/3`, initialized again from the value it replaces; `tick_interval/1` and `tick/2`, a pair, stepping itself on the host's ticks; `clock/2`, the easing clock a host that ticks gives; `request/2`, answering what its hook asks; and `segments/1`, its drawing as raw keyed segments a runtime streams. Each is optional, so a component without them is contained as before. 02 §7.1–§7.4 and §7.6 specify them and their dispatch functions.
- **Any component may add `prepare/2`** (#89): the data its placement builds once, at validation, from its settings and the context's stable fields, which every render receives as the `prepared` assign. It is pure, and a render given `prepared: nil` builds the data itself and renders the same. 02 §1.1 specifies it.
- **Any render may take the rows its host already holds** (#93, for macaw#465): a render answered as keyed parts, rows `{key, version, markup}` under a `scope`, receives the `held` assign, markup by `{scope, version}`, and may answer a held row's markup in place of drawing it. A render given `held: nil` draws every row and renders the same bytes. 02 §1.2 specifies it.
- **`render/2`** answers any value of the `Phoenix.HTML.Safe` protocol: a HEEx render, `{:safe, iodata}`, or a string, escaped.

**The dispatch functions** in `Macaw.Component` are how a host reaches a component. Each answers a value and never raises for a component's bad answer:
- **`component?/1`**: whether a module is loaded and uses `Macaw.Component`. **`info/1`** answers its `__component__/0`, or `:error` for a module that is not a component.
- **`parameters/1`**: `{:ok, parameters}` when every parameter passes `Macaw.Data.Parameter.check/1`, every name is a non-empty string and every bindable parameter has a default (§1.1), else `{:error, faults}`, each fault's path starting at the parameter's name.
- **`settings/2`**: given settings checked against the parameters by `Macaw.Data.Parameter.validate/2`, defaults filled in, and qualified parameters given as literals checked against `variables/2` (§1.1): `{:ok, settings}` or `{:error, faults}`.
- **`variables/2`** and **`bind/3`**: a document parameter's qualified parameters, and a document's settings with their bindings to state checked (§1.1).
- **`declarations/2`**: settings validated by `settings/2` first, then `declarations/1` called and its answer built by `Macaw.Component.Declarations.new/2` (§1.2): `{:ok, %Declarations{}}` or `{:error, faults}`. An answer of neither shape is `{:error, [{[], {:bad_declarations, answer}}]}`.
- **`budget/4`**, given the slot, the settings and the context (§1.4): `{:ok, nil}` for a component without `budget/4` or `budget/3`; otherwise `{:ok, rows}` for a positive integer or `nil`, and `{:error, {:bad_budget, answer}}` for anything else.
- **`reducer/4`**, given the same: `{:ok, nil}` for a component without `reducer/4` or `reducer/3`; otherwise `{:ok, reducer}` for `{name, count}`, `:none` or `nil`, and `{:error, {:bad_reducer, answer}}` for anything else (§1.4).
- **`order/3`**: `{:ok, []}` for a component without `order/2`; otherwise `{:ok, order}` for an order whose field keys are of `Macaw.Data.Source.Order`'s shape and whose role keys pass the slot's declarations, and `{:error, {:bad_order, answer}}` for anything else (§1.4).
- **`resolve_order/4`**: the same order in fields for a slot's resolved bindings, the one a request takes: `{:ok, order}` or `{:error, {:bad_order, answer}}` (§1.4).
- **`prepare/3`**, given the validated settings and the context: `{:ok, nil}` for a component without `prepare/2`; otherwise `{:ok, data}`, the component's own `{:error, faults}`, or `{:error, [{[], {:bad_prepare, answer}}]}` for anything else (02 §1.1).

**Faults** are `{path, reason}` pairs, the path a list of keys from the declaration's root, every fault at once, ordered by path (as in [macaw_data 01 §1.8](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema-faults)). `Macaw.Component.format_fault/1` words one as a line a person reads.

**Errors are values; renders are not guarded.** A component's raise in `render/2` or a transition is a crash its host's process takes, shown as the `crashed` drawn state (02 §6). Nothing in this library catches it.

```test:behavior-use
use defines __component__/0 from its options, refuses a missing name or kinds, an unknown option, a name that is not dotted lower-case words, an empty or unknown or duplicated kind, at compile time; the optional callbacks default
```

```test:behavior-inline
use takes inline:, false by default, and __component__/0 and info/1 answer it; an inline: that is no boolean is refused at compile time
```

```test:behavior-dispatch
component?/1 and info/1 tell a component from another module; parameters/1 checks every parameter by name; settings/2 validates and fills defaults; budget/4 answers nil without budget/3 and refuses a bad answer
```

```test:behavior-declarations
declarations/2 validates settings before calling the component, builds its answer, and answers a bad_declarations fault for an answer of neither shape; faults format as lines
```

### 1.1 Parameters {#components-parameters}

A component's settings schema is a map of **parameters**, one shape for every component, so the registry, the page validator, builder forms and an AI author read one form (macaw_compose#15). **The shape, `conforms?/2` and its validation are `Macaw.Data.Parameter`'s**, specified in [macaw_data 01 §2.2](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-parameters): sources take parameters before any component exists, so macaw_data owns the shape and components use it (the owner's decision, 2026-10-27, macaw_compose#109). What follows is how components use it.

**Parameters are static** (macaw_compose#137): `parameters/0` takes no settings, because settings are validated against it before `declarations/1` is called. A parameter whose legal values depend on data says so with `legal_for: {slot, field, fact}`, which the host that binds the slot resolves; the parameter itself doesn't change.

**Types.** A parameter's `type` is one of:
- a **data-model type** (`:time`, `:number`, `:category`, `:text`, `:point`; data holds no color, so a color a component takes is its own to check, §1.3, [macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-data));
- **`{:document, type}`**, a nested document of a document type, validated by its own kernel rules: how a whole visualize design is a cell's settings;
- **`:term`**, any value the component validates itself in `declarations/1`, allowed only for documents migrated from untyped forms (visualize's old variables), never for new parameters.

A parameter's value in a document is a literal, or, when the parameter is `bindable`, a **binding to a state source**: `bins: {:state, "bins"}` ([macaw_compose 03](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-sources)). Binding is closed by default: a parameter is bindable only when its component says so. Resolving a binding is the host's: a component always receives values.

- **A bindable parameter has a default** (`:bindable_without_default`), which is its value until its state source has one.
- **Declarations never read a bindable parameter,** so a binding can never change the page's shape after validation. `declarations/2` calls `declarations/1` with every bindable parameter at its **default**, whatever the settings give, and the kit checks that changing one changes no declaration (04 §2). The budget is the one exception (§1.4): it is a function evaluated at runtime, under a ceiling fixed at validation.
- **A change to a bound parameter re-applies the component:** the host passes the new value through `bound/3` (02 §7), or, for a `:pure` component, renders it with the new settings. It re-fetches only when the slot's budget changes.
- A design variable in visualize is a parameter (visualize#889); old untyped variables migrate as type `:term`.

**Qualified parameters of a document parameter** (#54, for [macaw_frame 01 §5.4](https://github.com/dcoai/macaw_frame/blob/main/spec/01-components.md#components-variables)). Parameters are static, so `parameters/0` can't list the variables of the document a `{:document, type}` parameter holds (a design's `threshold`), though a page binds them as it binds any parameter. A component whose settings hold a document says what they are through the optional callback **`variables(settings)`**, `{:ok, %{name => parameter}}` or `{:error, faults}` (a document that doesn't validate):
- **A qualified name** is `"<qualifier>.<variable>"`, a dot with a non-empty name on each side; the qualifier is the component's, the name its document gives the variables (`macaw_frame`'s `"vars.threshold"`). One that is no qualified name is `:not_qualified` at it, and one a parameter of `parameters/0` has is `:shadows_parameter`.
- **Each is a parameter**, checked by `Macaw.Data.Parameter.check/1`, its faults under its name. Its `bindable` is not the component's to say: **it is bindable when it has a default and a type other than `:term`**, since a binding's value is its default until the state has one and a `:term` can't be type-checked against a state.
- **`Macaw.Component.variables(module, settings)`** validates the settings by `settings/2`, then calls `variables/1` with every bindable parameter at its default and no qualified parameter, as `declarations/2` calls `declarations/1`, so the variables follow from the document alone. It answers `{:ok, %{}}` for a component without `variables/1`, `{:ok, parameters}` with each `bindable` set by the rule above, the component's own faults as given, `{[], :no_document}` for a component with `variables/1` and no `{:document, type}` parameter, and `{[], {:bad_variables, answer}}` for an answer of neither shape.
- **A literal:** `settings/2` takes a qualified name given in the settings (a use site's value of a variable) and checks it against its parameter, its type and values, by `Parameter.validate/2`; a qualified name `variables/2` doesn't answer is `:unknown_param`. One not given is not filled in: the document's own value holds. Declarations never read one: `declarations/2` hands `declarations/1` the settings without them.
- **A binding to a declared state source:** **`Macaw.Component.bind(module, settings, states)`** checks a cell's settings as a document writes them, each value a literal or `{:state, name}`, against the parameters and the qualified parameters, and each binding against `states`, the declared state sources, each `%{type: type}` and an optional `values` list ([macaw_compose 03 §1.4](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-bindings)). It answers `{:ok, bound}`, each bound parameter's state source by parameter, or every fault at once at `[param]`: the literals' faults as `settings/2`'s, first, since the variables follow from them; then `:unknown_param` for a name neither has; `{:unknown_state, name}`; `{:not_bindable, param}` for a parameter not `bindable` or a qualified one of type `:term`; `:bindable_without_default` for a qualified one without a default; `{:state_type, name, state_type, param_type}`; and for a parameter with `values`, `{:state_values, name}` for a state without `values` or with one outside them. So the core's surface validation and every adopter judge a binding the same way.
- **A change to a bound qualified parameter re-applies the component** as any bound parameter's does: its new value reaches a contained value through `bound/3` under its qualified name (02 §7), and the budget and the reducer read it in the settings.

```test:parameters-qualified
variables/2 answers a document's variables as qualified parameters, bindable with a default and a type other than term; no variables/1 answers none; a name not qualified or shadowing a parameter, a bad parameter, an answer of neither shape and a component with no document parameter are each a fault; settings/2 checks a qualified literal by its type and refuses an unknown one, and declarations never see one
```

```test:parameters-bind
bind/3 answers each binding's state source; an unknown parameter or state, a parameter not bindable, a term variable, a variable without a default, a state of another type and a state outside the parameter's values are each a fault at the parameter, every one at once; literal faults come first
```

```test:parameters-static
declarations/2 calls declarations/1 with every bindable parameter at its default whatever the settings give, and a parameter with a bad declaration or name is a fault at its name
```

### 1.2 Declarations {#components-declares}

`Macaw.Component.Declarations.new(answer, module)` builds the configured declarations from `declarations/1`'s answer, a keyword list or a map with atom keys, into `%Macaw.Component.Declarations{}`, checking every key, every fault at once; a key not in this table is `:unknown_key` at its path. `keys/0` is the keys in this table's order.

| Key | Value | Default | Buys |
|---|---|---|---|
| **`slots`** | typed inputs, by name, each with its requirements (§1.3) | `%{}` | any source works; faults found at validation (visualize.md C1) |
| **`writes`** | the **standard** state sources it writes, each with the value type it writes (§1.5) | `%{}` | interaction without wiring ([macaw_compose 03](https://github.com/dcoai/macaw/blob/main/spec/03-state.md)) |
| **`local`** | the `:local` keys it shares on the client bus, each with its domain type (§1.5) | `%{}` | shared hover and brush without the server |
| **`events`** | the names of the events it emits (§1.6) | `[]` | accurate view paths; cell actions |
| **`actions`** | its default actions: each sets one of its bindable parameters from a field of one of its events (§1.6) | `[]` | interaction that works with no wiring in the document |
| **`announces`** | the names of the announcements it may request (§1.6) | `[]` | one coordinated announcer |
| **`requests`** | the names of the requests its hook may ask its contained value (§1.9, 02 §7.3) | `[]` | keyboard reach and armed arrays answered on the server |
| **`observes`** | what it can observe, a subset of the closed vocabulary (§1.6) | `[]` | disclosure that matches (dcotek_web.md C3, C12) |
| **`shortcuts`** | the page shortcuts it offers (§1.6) | `[]` | page-wide keys under the viewer's control (WCAG 2.1.4) |
| **`reading`** | its reading load (§1.7) | `:glance` | reading vs skimming vs glancing (dcotek_web.md C3) |
| **`words`** | a word count, only with `reading: :read` | `nil` | attention over prose |
| **`stylesheets`** | generated stylesheets, each a CSS string, content-addressed (§1.8) | `[]` | self-contained base renders under a strict CSP |
| **`proxy_routes`** | media it needs from another origin (§1.8) | `[]` | nothing from another origin |
| **`isolation`** | `:pure` or `:contained` (§1.9) | `:pure` | a crash never takes down the page |
| **`access`** | the capability a viewer needs to see it, or `nil` (§1.9) | `nil` | consistent gating |

The static declarations (§1) and the render (02) complete what a component declares: **kinds**, **parameters**, **client hooks** and **static assets** are the module's; **element ids**, stable and derived from content structure, and **renders** in each mode are rules on its output (02 §5), checked by the kit; **drawn states** are every component's (02 §6).

**Names** throughout (of slots, roles, state, local keys, events, announcements, requests, shortcut actions, hooks and proxy routes) are non-empty strings. `Declarations.new/2` makes no atom from any of them.

**`declarations/1` is pure:** no I/O, no clock, no process. Equal settings give equal declarations. Because it runs at validation, the page DAG, the CSP plan, the observation plan and every budget ceiling exist before anything renders. The kit checks purity by calling it twice per fixture (04 §2).

```test:declares-defaults
an empty answer builds the defaults of every key, keys/0 is the fifteen in order, and a keyword list and a map build the same declarations
```

```test:declares-faults
an unknown key, and a bad value under each key, are each a fault at its path, every one at once, ordered by path; no atom is made from a name
```

### 1.3 Slots {#components-slots}

A **slot** is a typed input: `%{requires: %{role => requirement}, doc: "…"}`. Each **role** is a field the component reads from the slot's source, with what it requires of that field:

| Requirement key | Value | Default | Meaning |
|---|---|---|---|
| `type` | one of the six data-model types, or a non-empty list of them | required | the field's type |
| `window` | a boolean | `false` | the field must be the source's window field ([macaw_data 01 §1.5](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema-window)) |
| `identity` | a boolean | `false` | the field must be declared identity ([§1.4 of the schema](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema-identity)) |
| `quantity` | one of `Macaw.Data.Quantity.all/0` | `nil` | the field must measure it |
| `many` | a boolean | `false` | the role takes one or more fields (a chart's series) |
| `optional` | a boolean | `false` | the role may be left unbound |
| `doc` | a string | `nil` | the role's meaning for a person |

A slot's `doc` is optional; a slot with no roles reads whole rows (a table showing every field).

**The six types are macaw_data's:** `:time`, `:number`, `:category`, `:text`, `:point` and `:term` ([macaw_data 01 §1.2](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema)). **Data holds no color** ([macaw_data 01 §1.7](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-schema-colors), #99): a column of colors is a `:term` column, so a role that reads colors requires `:term`. The component reading it checks each value as a color with `Macaw.Layers.Color`, and a value that is none is its fault at the binding. A role requiring `:color` is the fault `{[:requires, role, :type], {:unknown_type, :color}}`, like any type that isn't one of the six.

```test:slots-term
a role requiring :term binds a :term field, holding colors; a role requiring :color is an unknown type; a :term role has no order
```

**Checking a binding before data flows.** `Macaw.Component.Slot.check(slot, schema, fields)` checks a binding of the slot to a source of a `Macaw.Data.Schema`, `fields` mapping each role to the field (or, for a `many` role, the non-empty list of fields) it reads. It answers `:ok` or `{:error, faults}`, each at `[role]`, every one at once:
- `:unbound`: a required role with no field. **A `window` role left unbound reads the schema's window field**, so a time series binds by its data alone;
- `{:missing, field}`: no such field in the schema, compared by either spelling;
- `{:type, wanted, got}`, `:not_window`, `:not_identity`, `{:quantity, wanted, got}`: the field fails a requirement;
- `:many`: a list given for a role that takes one field, or an empty list;
- `{:duplicate, field}`: a `many` role listing a field twice, by either spelling, once for each field repeated: no role reads one field twice (a table's column, a chart's series);
- `:unknown_role`: a role the slot doesn't require.

**Resolving a binding for render.** `Macaw.Component.Slot.resolve(slot, schema, fields)` answers, for fields `check/3` passes, the map a host puts in the context's `bindings` ([02 §2](02-rendering.md#components-context)): each bound role mapped to its field as a string, or for a `many` role the list of its fields. A `window` role left unbound holds the schema's window field, by the same rule as `check/3`; an optional role left unbound is absent. It is the one source of the defaulting rule, so the core and every adopter resolve a binding the same way. It answers `{:ok, resolved}`, and for fields `check/3` refuses, `check/3`'s faults; `Slot.resolve!/3` raises `ArgumentError` there, for a binding the caller already checked (#33).

Binding a slot (choosing its source and fields in a document) is the core's ([macaw_compose 06](https://github.com/dcoai/macaw/blob/main/spec/06-pages.md)); the check is here, so a component author and every host check bindings the same way.

```test:slots-shape
a slot of roles with every requirement key builds; a bad type, a non-boolean flag, an unknown quantity or key is a fault at its path
```

```test:slots-check
a binding passes when every role's field meets its requirements; an unbound window role reads the window field; every fault of a bad binding is reported at its role, every one at once, by either spelling
```

```test:slot-resolve
resolve/3 maps each bound role to its field as a string, a many role to its list; an unbound window role holds the window field, an unbound optional role is absent; a binding check/3 refuses answers its faults, and resolve!/3 raises there
```

### 1.4 Budget per slot {#components-budget}

A component that draws rows declares, for each slot, a **row budget** as a function of its settings and its measured size: `budget(slot, settings, size) → rows`, through the optional `budget/3` callback (§1), or `budget/4`, which reads the context's pixel ratio beside it (below). visualize's derivation (plot width by mark type, with a design override, its D-226, D-227 and D-230) is one implementation. It is called at runtime, so it may read bindable parameters' current values.

- **A component without a budget callback,** and a slot it answers `nil` for, reads at the host ceiling.
- **The host ceiling clamps every slot.** A slot whose budget exceeds the ceiling reads at the ceiling, reported as `reduced_by: :runtime` ([macaw_data 01](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-delivery)), and draws those rows. A component is never handed nothing because it asked for too much.
- **Sources are pooled at the largest budget** among their readers, and each reader is reduced to its own, reporting how (`reduced_by`). Clamping and pooling are the host's ([macaw_data 01 §6](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-budgets)); the budget is the component's.
- **The budget holds in every mode** (macaw_compose#29), evaluated at that mode's size, never the viewer's window (02 §5).
- **The budget reads the display's pixel ratio** (#60, for [macaw_frame 05 §2](https://github.com/dcoai/macaw_frame/blob/main/spec/05-data-and-state.md#data-budgets)): a component that counts device pixels asks for as many rows as the pixels it draws, so a Frame on a 2× display asks twice the points of a 1× one at the same CSS size.
  - **`Macaw.Component.budget(module, slot, settings, context)`** takes the context the host renders the instance in (02 §2), and evaluates the budget at its `size`, the mode's size.
  - **`budget(slot, settings, size, context)`**, an optional callback, is called when the component defines it, handed the context's `size` and the context, whose `ratio` it reads (`size` times `ratio` is the extent in device pixels).
  - **`budget(slot, settings, size)`** is called otherwise, handed the context's `size` alone, so it counts CSS pixels, read at ratio `1`. A component that has it is unchanged; one that defines both is asked the context-taking one alone.
  - The answer is judged the same whichever arity gave it. The kit asks each slot at ratio `2` as well, and a budget that falls as the ratio rises is a finding (04 §2).

- **A slot may ask for a row order,** through the optional `order(slot, settings)` callback: `[{field, :asc | :desc}, …]`, each field once, the first key deciding first ([macaw_data 01 §2.3](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-request)), from its settings (a table's sort column). `Macaw.Component.order/3` asks it, `[]` without the callback, a malformed answer a `bad_order` error. The host puts the order, resolved as below, in the slot's request, so a delivery capped at the budget holds **the first rows in that order**, not a sorted sample, and pools only slots that ask for the same order. The kit checks every fixture's slots' orders.

**An order key may name a role.** A component reads its fields through roles, so a key's field may be `{:role, name}`, a role of the slot: `[{{:role, "t"}, :desc}]` asks for the newest rows first, whichever field a document binds to `t`. `order/2` stays pure in its settings: the bindings never reach the callback, so an order can't depend on a document's field names, and a field key works as before, alone or beside a role key.

`Macaw.Component.order/3` checks role keys against the slot in the configured declarations for those settings (`declarations/2`, so bindable parameters at their defaults, §1.1). Each of these is `{:error, {:bad_order, answer}}`, as is any other malformed answer:
- a role the slot doesn't declare, a slot the component doesn't declare, or settings that build no declarations;
- a role named by two keys;
- a `many` role, which holds no one field to sort by;
- a role any of whose types has no order (`:point`, `:term`, [macaw_data 01 §2.3](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-request)), so that no binding `Slot.check/3` passes can fail the order against its schema.

**A host resolves an order before it builds a request.** `Macaw.Data.Source.Order` has no roles and doesn't learn them: a request's order is fields. `Macaw.Component.resolve_order(module, slot, settings, bindings)` answers `{:ok, order}`, an order of that shape, where `bindings` is the slot's resolved binding, `Slot.resolve/3`'s answer (§1.3):
- a role key takes the field the role is bound to, so a `window` role left unbound reads the schema's window field, by `Slot.resolve/3`'s rule;
- an optional role left unbound drops its key;
- a required role absent from `bindings`, or holding anything but one field's name, is `{:error, {:bad_order, answer}}`: bindings that are no slot's resolved binding are refused, never read as an order of fewer keys;
- a key on a field an earlier key already names is dropped, by either spelling. Two roles may bind one field (§1.3), and the later key could never decide anything, so a binding that passes is never refused for it;
- field keys are kept as given, and an order with no role key is `order/3`'s answer whatever `bindings` holds.

Sources pool on the resolved order, so two cells whose roles bind one field share a request. The budget doesn't see bindings: when a key drops, the budget still caps the rows, in the source's own order.

**A slot may name its reducer** (#54, for [macaw_frame 05 §3.3](https://github.com/dcoai/macaw_frame/blob/main/spec/05-data-and-state.md#data-request-reducer)): what keeps its picture when its rows are reduced, a line's M4 at its pixel width, a scatter or a sum no reduction ([macaw_data 01 §2.3](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-request), macaw_data#246). Through the optional **`reducer(slot, settings, size)`** callback, it answers the request's `reduce:`:
- **`{name, count}`**, a registered reducer by name and its own count (`{"m4", width}` in pixel columns, `{"lttb", n}` in rows); **`:none`**, never reduced, the budget only a ceiling; or **`nil`**, the host's default reducer.
- **`Macaw.Component.reducer(module, slot, settings, context)`** answers `{:ok, nil}` for a component without `reducer/4` or `reducer/3`, `{:ok, reducer}` for one of the three, a name a non-empty string and a count a positive integer, and `{:error, {:bad_reducer, answer}}` for anything else. Whether the name is a registered reducer is the host's to judge where its registry is, by finishing.
- **It reads the pixel ratio as the budget does** (#60): the optional **`reducer(slot, settings, size, context)`** is called when the component defines it, so an M4 count is in device pixel columns (`{"m4", ceil(width * ratio)}`), and `reducer/3` otherwise, at ratio `1`. A component that defines both is asked the context-taking one alone. The kit finds a count that falls as the ratio rises, under the same reducer's name (04 §2).
- **The host puts it in the slot's request** as `reduce:`, beside the budget, so pooled readers with different reducers share one fetch, each reduced its own way. Like the budget, it is called at runtime with the current values of bound parameters, at the mode's size, in the instance's context; a slot of a component without it is reduced by the host's default.

```test:reducer-answers
reducer/4 reaches reducer/3 for a slot and size, nil without it; {name, count}, :none and nil pass, and an empty name, a count that is no positive integer or another shape is a bad_reducer error; the kit reports a fixture's bad reducer per slot and size
```

```test:order-answers
a slot's order is reached through order/3, [] without order/2; an answer that is no order (a field twice, a bad direction, not a list, an improper list) is a bad_order error; the kit reports a fixture's bad order
```

```test:order-roles
order/3 answers a role key and a field key as given; an undeclared role, an undeclared slot, a role named twice, a many role, a role with an unordered type, and a role key with a bad direction or name are each a bad_order error; a field-keyed order doesn't ask for declarations
```

```test:order-resolve
resolve_order/4 answers a role key's bound field in place, beside a field key; an unbound window role reads the window field through Slot.resolve/3; an unbound optional role drops its key; a required role absent, or a list for a role, is a bad_order error; a later key on a field already named is dropped by either spelling; a field-keyed order is unchanged; order/3's refusals pass through; what it answers passes Order.shape/1 and Order.faults/2
```

```test:budget-ratio
budget/4 and reducer/4 hand a component's context-taking budget and reducer the context's size and the context, before a size-only arity, so a budget counting device pixels asks twice the points at ratio 2; a component with only the size-only arities answers the same at every ratio; a bad answer of either arity is refused
```

```test:budget-answers
a component's budget is reached through budget/4 for each slot and size, nil without budget/3, and an answer that is not a positive integer or nil is a bad_budget error
```

### 1.5 State a component writes and reads {#components-state}

- **`writes`** names the **standard** state sources a component writes and the value type it writes to each: `writes: %{"selection" => :identity, "window" => :window}`. Their meaning is built into the component. It writes them **only by emitting events**; the host applies the event. Any other state source is the page author's, written through a cell action ([macaw_compose 06](https://github.com/dcoai/macaw/blob/main/spec/06-pages.md#pages-actions)).
- **`local`** names keys in the `:local` scope it shares through the client bus (02 §8), with the domain type each carries: `local: %{"hover" => :time, "brush_band" => :window}`. Pixels never travel on the bus.
- **Exports** are not a component's declaration: the placement document declares them ([macaw_compose 03](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-exports)).
- **A component reads state it doesn't write** through a parameter binding (§1.1) or a slot bound to the state source. It never reads another component.

**The vocabulary is `Macaw.Component.State`'s,** so a component and every host agree on it by construction:
- `standard/0`, the standard state sources and the value types each takes: `"selection"` takes `:identity`; `"window"` takes `:window`; a scene's `"camera"` takes `:camera` and its `"breakpoints"` take `:breakpoints`. A name not among them in `writes` is `{:not_standard, name}`; a type it doesn't take, `{:type, name, type}`.
- `types/0`, the value and domain types: `:time`, `:number`, `:category`, `:text`, `:point`, `:identity`, `:window`, `:box`, `:camera` and `:breakpoints`. A `local` key's type is one of the first eight.
- `conforms?(type, value)`: whether a value is of a type. `:identity` is a scalar (a string, a number or an atom other than a boolean) or a non-empty map of field to scalar; `:window` is `nil`, `%{last: seconds}` with positive seconds, or `%{from: a, to: b}` with both instants or both numbers, `a` not after `b`, either form with an optional `as_of` instant; `:box` is `%{west, south, east, north}` in degrees ([macaw_data's box](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-request)); `:camera` is a map and `:breakpoints` a list, whose meaning is the scene's; the data-model types are `Macaw.Data.Parameter.conforms?/2`'s.

The preferences (`theme`, `zone`, `units`, `shortcuts`, `locale`) are state sources too, but a component never writes them: they reach it in its context (02 §2), and a theme chooser sets one through a cell action.

```test:state-vocabulary
standard/0 and types/0 are the vocabulary; writes outside it or of a type a source doesn't take are faults; a local key of a type that isn't a domain type is a fault
```

```test:state-conforms
conforms?/2 accepts each type's values and refuses others: identities scalar or map, windows of both forms with as_of, boxes in degrees, for generated values
```

### 1.6 Events, announcements, observation and shortcuts {#components-events}

**Events.** `events` names every event the component emits, in the shared struct, `Macaw.Data.Event` ([macaw_data 01 §8](https://github.com/dcoai/macaw_data/blob/main/spec/01-sources.md#sources-event)); each emission carries its initiator.
- **Event names are unique within one component's declarations** (`{:duplicate, name}`). The events a component declares are every event it emits, including those its runtime raises when its configuration enables them (a visual's `brush`, `select` and `pick`). So a configuration that declares one of those names beside the runtime's is a fault naming both. A component kind's runtime names are reserved by being declared, for that kind only: another kind may use the same name for its own event. There is no namespace and no separate field: `initiator` already separates visitor from system, and one list of names is what view paths and records key on (macaw_compose#73, #91; visualize#955).
- `Declarations.emits?(declarations, name)` says whether a name is declared. A host drops an event whose name is not, and the kit checks that every event a component's fixtures produce is declared (04 §2).

**Announcements.** `announces` names the announcements the component may request. A request is `%{name, text, politeness}`, `politeness` `:polite` or `:assertive`, built by `Macaw.Component.Announcement.new(declarations, attrs)`, which answers `{:ok, request}` or `{:error, faults}`: an undeclared name is `{:undeclared, name}`, empty text `:empty`. Components never render a live region; the announcer is the host's ([macaw_compose 10 §4](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-a11y)), and the client form of the request is 02 §8's.

**Observation.** `observes` is a subset of the closed vocabulary, `Macaw.Component.observations/0`: `view`, `dwell`, `hover_item`, `focus_item`, `activate`, `select`, `brush`, `copy` and `scroll_into_view`, in that order, given as atoms or their spellings and kept as atoms from the vocabulary. **Nothing is emitted unless the host enables it**, so a component used without a host plan reports nothing ([macaw_compose 10 §5](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-observation)).

**Shortcuts.** `shortcuts` lists the page-wide shortcuts the component offers, each `%{key, action, description}`: `key` a `KeyboardEvent.key` value (a single printable character, or a named key such as `"ArrowUp"`), `action` a name, `description` a non-empty string for the help dialog. Two shortcuts on one key in one component are `{:duplicate_key, key}`. The page accepts or drops each, refuses two on one key across a page, and lets the viewer turn off or remap every single-character one; that registry is the host's. **Key bindings that aren't page-wide are focus-scoped** and need no declaration.

**Default actions.** `actions` says what the component's events do when its placement says nothing: each `%{on: event, set: parameter, value: {:event, path}}` sets one of its own **bindable** parameters (§1.1) from a field of one of its events. **A component still never decides what an event means:** the placement does, and these are defaults it overrides ([macaw_compose 03 §1.3](https://github.com/dcoai/macaw/blob/main/spec/03-state.md#state-actions)). The host names and holds the state each one binds; the component names none. They are data, not a callback, so a host, a builder and the kit can read them.
- **The event paths** are the five fields of an event an action may read, `Declarations.event_paths/0`, the list macaw_compose 03 §1.3 takes: `{:event, :value}`, `{:event, [:value, key]}` (an entry of a map value), `{:event, :identity}`, `{:event, [:identity, field]}` and `{:event, [:row, field]}`, `key` and `field` non-empty strings.
- **An event that must change two values carries both.** A sort button that flips the order on a second click renders the next `{sort, order}` as its value, and two actions set each from `[:value, "sort"]` and `[:value, "order"]`: no action looks at the current state.
- **Checked by `Declarations.new/2`, every fault at once, under `[:actions, i]`:** the actions not a list `{:not_a_list, other}` at `[:actions]`; an action not a map `{:not_a_map, other}`; a missing `on`, `set` or `value` `:required` at its key, another key `:unknown_key`; an `on` not among `events` `{:undeclared, event}`; a `value` outside the five paths `{:not_an_event_path, value}`; and, given the component module, a `set` naming no parameter `{:unknown_param, name}` and one not bindable `{:not_bindable, name}` (with no module, as for `isolation`, the parameters aren't checked). Names given as atoms are read as their spelling, and no atom is made.

```test:events-actions
default actions build with every name a string, kept in their order, and default to none; each fault is at its path under [:actions, i], all at once; event_paths/0 is the five paths
```

```test:events-unique
a duplicated event name is a fault naming it, emits?/2 answers declared names, and announcement requests are built only for declared names with text and a politeness
```

```test:events-observation-shortcuts
observes takes the vocabulary by atom or spelling and refuses anything else; shortcuts need a key, an action and a description, one per key
```

### 1.7 Reading load {#components-reading}

Every component declares its reading load, so attention analysis ([macaw_compose 08](https://github.com/dcoai/macaw/blob/main/spec/08-records.md#records-attention)) treats a chart differently from an article:
- **`:glance`:** a value, a chart's shape. The default.
- **`:scan`:** a table, a list, a visual over many items.
- **`:read`:** prose sections, which may also give a word count in `words`, a non-negative integer. `words` with any other reading load is `:words_without_read`.

It may depend on settings, never on delivered data, since it is a declaration: visualize derives `:scan` from a design that draws a table or many series, `:glance` otherwise.

```test:reading-load
reading is one of the three, glance by default; words is a count only with read
```

### 1.8 Assets, hooks, stylesheets and proxy routes {#components-assets}

Everything a component loads comes from `'self'` under the strict policy ([macaw_compose 10 §1](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-csp)). A component declares what that needs, and the host serves it.
- **Client hooks** (static, `hooks:` on `use`): a map from a hook's name, as a LiveView hook is named (`"Cards"`, a capitalized word of letters and digits), to the path of its static file in the component's package, relative (`"priv/static/cards.js"`), ending in `.js`, without `..`. A hook may import sibling files of its package, and the shared client module, `"/macaw_component/client.js"` (02 §8.2), which the host serves from `macaw_component`'s `priv/static`. Macaw adds no build step and no third-party JS; a host imports the enabled packages' hooks in its own JS, which `macaw_live` generates from the registry.
- **A hook file's default export is the hook object** (#58, for [macaw_live 05 §2](https://github.com/dcoai/macaw_live/blob/main/spec/05-client.md#live-client-hooks)): `export default {…}`, `export default Cards`, or `export { Cards as default }`, never a function or a class. So a host imports every hook one way, `import Cards from "/…/cards.js"`, and a generated hooks module needs nothing of a file but its path. **`use` checks it when the component compiles:** it reads each declared hook file, from the root of the package the component is compiled in (the nearest directory above its source holding a `mix.exs`), and refuses a file it can't read, or whose default export isn't the hook object, with an `ArgumentError` naming the hook and the file. Comments are not read as code. The files are the module's external resources, so editing one recompiles the component.
- **Static assets** (static, `assets:` on `use`): paths of the same form, ending in `.css`, `.svg`, `.png`, `.webp`, `.woff2` or `.json`.
- **Generated stylesheets** (configured, `stylesheets`): CSS a document defines at runtime, such as a design's motion, under the delivery rule's third case. Each is content-addressed: `Macaw.Component.Stylesheet.path(css)` is `"/assets/" <> hex <> ".css"`, `hex` the lowercase SHA-256 of its bytes, so the same document always yields the same file and base renders capture it. A stylesheet with an `@import` or a `url(` that is not same-origin (a `data:` URL is allowed in `url(`) is an `:origin` fault at `[:stylesheets, index]`.
- **Proxy routes** (configured, `proxy_routes`): each `%{name, url, types}`: `url` an `https://` URL template whose `{name}` placeholders the component fills, and `types` the non-empty list of content types it accepts (`"image/png"`). The host mounts the one proxy, enables origins explicitly and refuses everything else ([macaw_compose 10 §1.1](https://github.com/dcoai/macaw/blob/main/spec/10-web.md#web-proxy)); `Macaw.Component.Proxy.path(component, route, values)` answers `{:ok, path}`, the same-origin path a render uses, `"/macaw/proxy/<component>/<route>/<digest>?<values>"`, the values query-encoded in name order; a placeholder of the route's template without a value is `{:error, {:placeholders, missing}}`. So a page holds same-origin URLs only.
- **A route's digest** (#58, for [macaw_live 06 §1.2](https://github.com/dcoai/macaw_live/blob/main/spec/06-assets.md#live-assets-proxy-routes)): a route's template may follow a cell's settings (a tile layer's provider), so two placements of one component may declare one route name with different templates. A route is identified by its component, its name and its digest, `Proxy.digest(route)`, the first 16 hex digits of `Macaw.Layers.Document.digest/1` of `{url, types}` (itself a SHA-256), so the two get two paths and never collide; the name doesn't enter it. Types that aren't data are `Document.digest/1`'s faults, `{:error, faults}` from `digest/1` and `{:error, {:bad_route, faults}}` from `path/3`.

```test:assets-static
hooks and assets on use are checked at compile time: names, relative paths without .., known extensions
```

```test:assets-hook-export
a hook file whose default export is an identifier, an object literal or a name exported as default compiles; one exporting a function, one with no default export outside a comment, and a missing file are each refused at compile time naming the hook and the file
```

```test:assets-proxy-digest
a route's path carries its digest, the first 16 hex of Document.digest/1 of its url and types; one name with another template or other types has another path, and the name doesn't change the digest; types that aren't data are a bad_route error
```

```test:assets-configured
a stylesheet's path is its SHA-256, the same CSS the same path; a stylesheet importing another origin is a fault; proxy routes need an https template and content types, and their paths are same-origin
```

### 1.9 Isolation and access {#components-isolation}

- **`isolation`**: `:pure` components (Markdown, cards) render in the page's process from their settings and deliveries. A **`:contained`** component, one with server work, is a pure value with transitions (02 §7), held by its host in a process of its own. Declaring `:contained` without exporting all four transitions is `{:missing, callbacks}` at `[:isolation]`.
- **`requests`**: the names of what a component's hook may ask its value (02 §7.3), non-empty strings, each once (`:bad_name`, `{:duplicate, name}`). A host passes on a hook's request only under a declared name. Requests are answered by a value, so declaring one needs `isolation: :contained` (`:not_contained` at `[:requests]`), and, given the component module, its `request/2` (`{:missing, ["request/2"]}` at `[:requests]`).
- **`access`**: the name of the capability a viewer needs to see the component, a non-empty string, or `nil`. The host gates it before rendering, the same way for every component; the component never checks the viewer itself.

```test:isolation-access
contained isolation requires the four transitions, naming the missing ones; access is a capability name or nil
```

```test:isolation-requests
requests are names, each once, defaulting to none; declaring one needs contained isolation and the module's request/2, each missing a fault at requests
```

## 2. Kinds {#components-kinds}

A component offers one or more **kinds**, one `render/2` clause per kind:

```elixir
use Macaw.Component, name: "site.menu", kinds: [:navigation, :content]

def render(:navigation, assigns), do: ~H"<nav aria-label={@label}><ul>…</ul></nav>"
def render(:content, assigns),    do: ~H"<ul class=\"cards\">…</ul>"
```

- **The kinds** are `Macaw.Component.kinds/0`: `:navigation`, `:content`, `:control` and `:container`.
- **Kinds are checked against the clauses at compile time:** every declared kind has a `render/2` clause whose first argument is that kind or matches any value, and a clause for a kind the component doesn't declare is an error, so a missing clause never fails at runtime. A component without `render/2` doesn't compile.
- **A cell names its kind,** defaulting from where it sits; validating that the kind is offered and allowed there is the core's ([macaw_compose 05 §5](https://github.com/dcoai/macaw/blob/main/spec/05-components.md#components-containers)).
- **Each kind carries rules its output is checked against** (02 §4).
- **Kind and mode are separate axes.** Kind is the argument; mode comes in the context (02 §2). Most components render the same markup in every mode, and the host changes what it wraps around it.

(macaw_compose#8, question 2.)

```test:kinds-clauses
every declared kind needs a render clause, a catch-all covers them all, a clause for an undeclared kind or a missing render is a compile error, and kinds/0 is the four
```
