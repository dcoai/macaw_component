defmodule Macaw.Component.Test.Cards do
  @moduledoc false
  # A pure component of two kinds, with parameters, slots, events and a budget.
  use Macaw.Component,
    name: "test.cards",
    kinds: [:navigation, :content],
    hooks: %{"Cards" => "test/support/hooks/cards.js"},
    assets: ["priv/static/cards.css"]

  @impl true
  def parameters do
    %{
      "columns" => %{type: :number, default: 3, values: [1, 2, 3, 4]},
      "label" => %{type: :text, default: "Cards"},
      "bins" => %{type: :number, default: 10, bindable: true}
    }
  end

  @impl true
  def declarations(settings) do
    {
      :ok,
      # A declaration that would follow a bindable parameter if declarations read it.
      slots: %{"items" => %{requires: %{"title" => %{type: :text}}}},
      events: ["open"],
      announces: ["opened"],
      reading: :scan,
      words: nil,
      access: if(settings["bins"] == 10, do: nil, else: "leaked")
    }
  end

  @impl true
  def budget("items", settings, {w, _h}), do: max(1, div(trunc(w), 40)) * settings["columns"]
  def budget(_slot, _settings, _size), do: nil

  @impl true
  def render(:navigation, _assigns),
    do: {:safe, ~s(<nav aria-label="Cards"><a href="/a">A</a></nav>)}

  def render(:content, _assigns), do: {:safe, ~s(<ul class="cards"></ul>)}
end

defmodule Macaw.Component.Test.Fixed do
  @moduledoc false
  # A component whose behavior is fixed: every default.
  use Macaw.Component, name: "test.fixed", kinds: [:content]

  @impl true
  def render(_kind, _assigns), do: {:safe, "<p>fixed</p>"}
end

defmodule Macaw.Component.Test.Scene do
  @moduledoc false
  # A contained component: a value with its four transitions.
  use Macaw.Component, name: "test.scene", kinds: [:content]

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained, writes: %{"camera" => :camera}}

  @impl true
  def init(settings, context),
    do: %{settings: settings, instance: context.instance, slots: %{}, size: context.size}

  @impl true
  def delivery(value, slot, delivery), do: put_in(value.slots[slot], delivery)
  @impl true
  def size(value, size), do: %{value | size: size}
  @impl true
  def bound(value, name, new), do: put_in(value.settings[name], new)

  @impl true
  def render(:content, _assigns), do: {:safe, "<div></div>"}
end

defmodule Macaw.Component.Test.Uncontained do
  @moduledoc false
  # Declares :contained without its transitions.
  use Macaw.Component, name: "test.uncontained", kinds: [:content]

  @impl true
  def declarations(_settings), do: {:ok, isolation: :contained}

  @impl true
  def render(:content, _assigns), do: {:safe, ""}
end

defmodule Macaw.Component.Test.Answers do
  @moduledoc false
  # Answers whatever the settings ask for, to reach every shape of a bad answer.
  use Macaw.Component, name: "test.answers", kinds: [:content]

  @impl true
  def parameters, do: %{"answer" => %{type: :term, default: :ok}}

  @impl true
  def declarations(%{"answer" => answer}), do: answer

  @impl true
  def budget(_slot, %{"answer" => answer}, _size), do: answer

  @impl true
  def order(_slot, %{"answer" => answer}), do: answer

  @impl true
  def reducer(_slot, %{"answer" => answer}, _size), do: answer

  # Without a document parameter, never asked: variables/2 answers :no_document.
  @impl true
  def variables(%{"answer" => answer}), do: answer

  @impl true
  def render(:content, _assigns), do: {:safe, ""}
end

defmodule Macaw.Component.Test.BadParameters do
  @moduledoc false
  use Macaw.Component, name: "test.bad_parameters", kinds: [:content]

  @impl true
  def parameters,
    do: %{
      "" => %{type: :number},
      "open" => %{type: :number, bindable: true},
      "kind" => %{type: :nope}
    }

  @impl true
  def render(:content, _assigns), do: {:safe, ""}
end

defmodule Macaw.Component.Test.Package do
  @moduledoc false
  # A package: two components and a member of another behavior.
  def __members__, do: [Macaw.Component.Test.Cards, String, Macaw.Component.Test.Fixed]
end

defmodule Macaw.Component.Test.Clash do
  @moduledoc false
  # A component named and hooked as Cards is.
  use Macaw.Component,
    name: "test.cards",
    kinds: [:content],
    hooks: %{"Cards" => "test/support/hooks/other.js"}

  @impl true
  def render(:content, _assigns), do: {:safe, ""}
end

defmodule Macaw.Component.Test.ClashPackage do
  @moduledoc false
  def __members__, do: [Macaw.Component.Test.Cards, Macaw.Component.Test.Clash, NoSuchMember]
end

defmodule Macaw.Component.Test.OtherPackage do
  @moduledoc false
  def __members__, do: [Macaw.Component.Test.Clash]
end

defmodule Macaw.Component.Test.Documents do
  @moduledoc false
  # A document parameter whose variables/1 answers whatever the "answer" setting says, to
  # reach every shape of a bad answer.
  use Macaw.Component, name: "test.documents", kinds: [:content]

  @impl true
  def parameters,
    do: %{
      "design" => %{type: {:document, :design}, default: %{}},
      "answer" => %{type: :term, default: {:ok, %{}}}
    }

  @impl true
  def variables(%{"answer" => answer}), do: answer

  @impl true
  def render(:content, _assigns), do: {:safe, ""}
end

defmodule Macaw.Component.Test.Dense do
  @moduledoc false
  # A pure component that counts device pixels (spec/01 §1.4): only the context-taking
  # budget/4 and reducer/4, one point and one M4 column a device pixel across.
  use Macaw.Component, name: "test.dense", kinds: [:content]

  @impl true
  def declarations(_settings), do: {:ok, slots: %{"points" => %{}}}

  @impl true
  def budget("points", _settings, {w, _h}, context), do: max(1, ceil(w * context.ratio))
  def budget(_slot, _settings, _size, _context), do: nil

  @impl true
  def reducer("points", _settings, {w, _h}, context), do: {"m4", max(1, ceil(w * context.ratio))}
  def reducer(_slot, _settings, _size, _context), do: nil

  @impl true
  def render(:content, _assigns), do: {:safe, "<p>Points</p>"}
end
