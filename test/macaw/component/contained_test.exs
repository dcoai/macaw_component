defmodule Macaw.Component.ContainedTest do
  # The contained value's optional callbacks (spec/02 §7.1–§7.5): initializing again,
  # ticks, requests, the easing clock, and the crossing.
  use ExUnit.Case, async: true

  alias Macaw.Component
  alias Macaw.Component.{Assigns, Context, Declarations}
  alias Macaw.Component.Test.{Broken, Cards, Honest, Scene}
  alias Macaw.Data.Delivery

  @now ~U[2026-10-28 12:00:00Z]
  @rows Delivery.new!(for i <- 1..10, do: %{n: i})

  defp context do
    {:ok, context} = Context.new(mode: :live, instance: "c1", size: {640, 400}, now: @now)
    context
  end

  defp glide, do: Component.init(Honest.Glide, %{}, context())

  @tag verifies: "contained-reinit"
  test "contained-reinit: init/4 carries the replaced value through init/3, else starts cold" do
    held = Component.delivery(Honest.Glide, glide(), "rows", @rows)
    assert held.shown == 10

    again = Component.init(Honest.Glide, %{}, context(), held)
    assert {again.shown, again.target} == {10, 10}
    assert again == Component.init(Honest.Glide, %{}, context(), held)

    # A value it doesn't recognize starts it cold.
    assert Component.init(Honest.Glide, %{}, context(), %{other: true}) == glide()

    # Without init/3, init/2: cold.
    scene = Component.init(Scene, %{"zoom" => 1}, context())
    scene = Component.delivery(Scene, scene, "frames", @rows)
    assert Component.init(Scene, %{"zoom" => 1}, context(), scene).slots == %{}

    assert_raise ArgumentError, ~r/not a contained component/, fn ->
      Component.init(Cards, %{}, context(), %{})
    end
  end

  @tag verifies: "contained-ticks"
  test "contained-ticks: tick_interval/2 and tick/3 over the pair, and without it" do
    easing =
      Component.delivery(Honest.Glide, Component.clock(Honest.Glide, glide(), 0), "rows", @rows)

    assert Component.tick_interval(Honest.Glide, easing) == {:ok, 16}
    stepped = Component.tick(Honest.Glide, easing, 50)
    assert stepped.ms == 50
    assert stepped == Component.tick(Honest.Glide, easing, 50)

    settled = Component.tick(Honest.Glide, stepped, 100)
    assert Component.tick_interval(Honest.Glide, settled) == {:ok, nil}

    # Without both callbacks: never ticked, nothing to step.
    assert Component.tick_interval(Scene, %{}) == {:ok, nil}
    assert Component.tick_interval(Broken.Ticks, %{steps: 0}) == {:ok, nil}
    assert Component.tick(Broken.Ticks, %{steps: 0}, 16) == %{steps: 0}
    assert Component.tick(Scene, %{size: {1, 1}}, 16) == %{size: {1, 1}}

    assert Component.tick_interval(Broken.Callbacks, %{flaw: "interval"}) ==
             {:error, {:bad_tick_interval, 0}}

    for call <- [
          fn -> Component.tick_interval(Cards, %{}) end,
          fn -> Component.tick(Cards, %{}, 16) end
        ] do
      assert_raise ArgumentError, ~r/not a contained component/, call
    end
  end

  @tag verifies: "contained-requests"
  test "contained-requests: request/3 answers the answer and the value, or an error" do
    value = Component.delivery(Honest.Glide, glide(), "rows", @rows)

    assert {:ok, {:armed, armed}} = Component.request(Honest.Glide, value, {"arm", nil})
    assert armed.armed

    assert Component.request(Honest.Glide, value, {"key", "next"}) ==
             {:ok, {%{at: "next", shown: 10}, value}}

    assert Component.request(Scene, %{}, {"arm", nil}) == {:error, :no_request}

    assert Component.request(Broken.Callbacks, %{}, {"arm", nil}) ==
             {:error, {:bad_request, :armed}}

    assert_raise ArgumentError, ~r/not a contained component/, fn ->
      Component.request(Cards, %{}, {"arm", nil})
    end
  end

  @tag verifies: "contained-easing"
  test "contained-easing: the clock starts an ease that ticks draw to its target" do
    clocked = Component.clock(Honest.Glide, glide(), 1_000)
    easing = Component.delivery(Honest.Glide, clocked, "rows", @rows)
    assert {easing.shown, easing.target, easing.started} == {0, 10, 1_000}
    assert Component.tick_interval(Honest.Glide, easing) == {:ok, 16}

    half = Component.tick(Honest.Glide, easing, 1_000 + div(Honest.Glide.duration(), 2))
    assert half.shown == 5
    assert half == Component.tick(Honest.Glide, easing, 1_000 + div(Honest.Glide.duration(), 2))
    assert Component.tick_interval(Honest.Glide, half) == {:ok, 16}

    done = Component.tick(Honest.Glide, half, 1_000 + Honest.Glide.duration())
    assert done.shown == 10
    assert Component.tick_interval(Honest.Glide, done) == {:ok, nil}

    # Given no clock: the target at once, nothing to tick.
    unclocked = Component.delivery(Honest.Glide, glide(), "rows", @rows)
    assert unclocked.shown == 10
    assert Component.tick_interval(Honest.Glide, unclocked) == {:ok, nil}

    # No clock/2, or clock/2 without the tick pair: the value as given.
    assert Component.clock(Scene, %{size: {1, 1}}, 5) == %{size: {1, 1}}
    assert Component.clock(Broken.Ticks, %{steps: 0}, 5) == %{steps: 0}
  end

  @tag verifies: "contained-reduced-motion"
  test "contained-reduced-motion: under reduce a value draws its target at once, and eases on under full" do
    {:ok, reduce} =
      Context.new(mode: :live, instance: "c1", size: {640, 400}, now: @now, motion: :reduce)

    reduced = Component.init(Honest.Glide, %{}, reduce)
    clocked = Component.clock(Honest.Glide, reduced, 1_000)
    drawn = Component.delivery(Honest.Glide, clocked, "rows", @rows)
    assert {drawn.shown, drawn.target, drawn.started} == {10, 10, nil}
    assert Component.tick_interval(Honest.Glide, drawn) == {:ok, nil}

    # Initialized again under full motion from it: its state kept, the next target eased.
    full = Component.init(Honest.Glide, %{}, context(), drawn)
    assert {full.shown, full.target, full.motion} == {10, 10, :full}
    full = Component.clock(Honest.Glide, full, 2_000)
    easing = Component.delivery(Honest.Glide, full, "rows", Delivery.new!([%{n: 1}, %{n: 2}]))
    assert {easing.shown, easing.target, easing.started} == {10, 2, 2_000}
    assert Component.tick_interval(Honest.Glide, easing) == {:ok, 16}
    half = Component.tick(Honest.Glide, easing, 2_000 + div(Honest.Glide.duration(), 2))
    assert half.shown == 6
  end

  @tag verifies: "contained-crossing"
  test "contained-crossing: the value crosses whole, its binaries by reference" do
    scene = fn bytes ->
      for i <- 1..2_500, into: %{} do
        {"item-#{i}", %{x: i * 1.5, y: i * 0.5, segment: :binary.copy(<<?a>>, bytes)}}
      end
    end

    value = Map.put(glide(), :scene, scene.(100))
    page = self()

    cell =
      spawn(fn ->
        receive do
          {:send, value} -> send(page, {:value, value})
        end
      end)

    send(cell, {:send, value})
    assert_receive {:value, ^value}

    {:ok, declarations} = Declarations.new([isolation: :contained], nil)

    {:ok, assigns} =
      Assigns.new(
        context: context(),
        settings: %{},
        declarations: declarations,
        drawn: :live,
        deliveries: %{},
        value: value
      )

    assert assigns.value === value

    assert Phoenix.HTML.safe_to_string(Honest.Glide.render(:content, assigns)) ==
             "<p>Showing 0 of 0 rows</p>"

    assert :erts_debug.flat_size(scene.(100)) == :erts_debug.flat_size(scene.(10_000))
  end

  @tag verifies: "contained-segments"
  test "contained-segments: segments/2 answers the drawing, :none without the callback, and every fault of a malformed answer" do
    strip = Component.init(Honest.Strip, %{}, context())

    assert Component.segments(Honest.Strip, strip) ==
             {:ok, {"d640", [{"axis", "d1", <<1, 2, 3>>}, {"marks", "d640", ["w", [128]]}]}}

    assert Component.segments(Honest.Glide, glide()) == :none
    assert Component.segments(Scene, %{}) == :none

    answer = &Component.segments(Broken.Segments, %{answer: &1})
    long = String.duplicate("k", 256)

    assert answer.({"d1", []}) == {:ok, {"d1", []}}

    assert answer.({"d1", [{"a", "d1", ["x", ?y | "z"]}]}) ==
             {:ok, {"d1", [{"a", "d1", ["x", ?y | "z"]}]}}

    assert answer.({"", [{long, :d1, [256]}, {long, "d1", "ok"}, :entry]}) ==
             {:error,
              {:segments,
               [
                 {[:segments, 0, :bytes], {:type, :iodata}},
                 {[:segments, 0, :key], {:too_long, 255}},
                 {[:segments, 0, :token], {:type, :string}},
                 {[:segments, 1], {:duplicate_key, long}},
                 {[:segments, 1, :key], {:too_long, 255}},
                 {[:segments, 2], {:type, :segment}},
                 {[:token], {:type, :string}}
               ]}}

    for malformed <- [
          [{"a", "d1", "x"}],
          {"d1", :segments},
          {"d1", [{"a", "d1", "x"} | :tail]},
          nil
        ] do
      assert answer.(malformed) == {:error, {:segments, [{[], {:type, :drawing}}]}}
    end

    assert answer.({"d1", [{"a", "d1", ["x" | :tail]}]}) ==
             {:error, {:segments, [{[:segments, 0, :bytes], {:type, :iodata}}]}}

    assert_raise ArgumentError, ~r/not a contained component/, fn ->
      Component.segments(Cards, %{})
    end
  end
end
