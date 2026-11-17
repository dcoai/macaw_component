defmodule Macaw.Component.VisualTest do
  # The visual check set (spec/04 §4).
  use ExUnit.Case, async: true

  alias Macaw.Component.Conformance
  alias Macaw.Component.Test.{Block, Chart, Inline}
  alias Macaw.Data.Delivery

  @now ~U[2026-10-28 12:00:00Z]

  defp fixtures(settings \\ %{}) do
    [
      %{settings: settings, deliveries: %{"points" => Delivery.new!([%{v: 3}, %{v: 7}])}},
      %{settings: settings, deliveries: %{"points" => Delivery.new!([%{v: 5}])}}
    ]
  end

  defp visual(flaw),
    do:
      Conformance.check(Chart,
        fixtures: fixtures(%{"flaw" => flaw}),
        check_sets: [:visual],
        now: @now
      )

  defp visual(component, flaw),
    do:
      Conformance.check(component,
        fixtures: fixtures(%{"flaw" => flaw}),
        check_sets: [:visual],
        now: @now
      )

  defp whats(findings, check), do: for({^check, {_where, what}} <- findings, do: what)

  @tag verifies: "kit-visual"
  test "an honest visual passes every check and the visual set" do
    assert Conformance.check_sets() == [:visual]
    assert Conformance.checks(:visual) == {:ok, [:image, :table, :tab_stop, :token, :svg]}
    assert visual("none") == []
  end

  @tag verifies: "kit-visual"
  test "the visual set finds each visual rule broken" do
    assert :no_image in whats(visual("no_image"), :image)
    assert [{:unnamed, "svg" <> _} | _] = whats(visual("unnamed_image"), :image)
    assert [{:undescribed, "svg" <> _} | _] = whats(visual("undescribed"), :image)
    assert :no_table in whats(visual("no_table"), :table)
    assert [{:unnamed_table, _} | _] = whats(visual("unnamed_table"), :table)
    assert [{:unscoped_header, "th" <> _} | _] = whats(visual("unscoped"), :table)
    assert {:tab_stops, 2} in whats(visual("two_stops"), :tab_stop)
    assert [{:no_token, _} | _] = whats(visual("no_token"), :token)
    assert {:same_token, "fixture 2"} in whats(visual("constant_token"), :token)
    assert :canvas in whats(visual("canvas_everywhere"), :svg)
  end

  @tag verifies: "kit-visual"
  test "a token check with no two deliveries to tell apart is a no_probe finding" do
    one = [hd(fixtures())]

    assert Conformance.check(:token, Chart, fixtures: one, now: @now) ==
             [token: {{"fixture 1", nil, nil}, {:no_probe, :token}}]
  end

  defp wheres(findings, check), do: for({^check, {where, what}} <- findings, do: {where, what})

  @tag verifies: "inline-phrasing"
  test "inline-phrasing: an inline component passes the visual set with its summary and no table or tab stop; a tab stop, an interactive descendant or a block element is a finding in every mode" do
    assert {:ok, %{inline: true}} = Macaw.Component.info(Inline)
    assert visual(Inline, "none") == []

    # A tab stop on its image, in every mode, named.
    stops = wheres(visual(Inline, "tab_stop"), :tab_stop)
    assert [{_, {:interactive, "svg" <> _}} | _] = stops
    assert stops |> Enum.map(fn {{_, _, mode}, _} -> mode end) |> Enum.uniq() |> length() == 4

    # An interactive descendant that is no tab stop of the image's.
    assert {:interactive, "button" <> _} =
             visual(Inline, "button")
             |> whats(:tab_stop)
             |> Enum.find(&match?({_, "button" <> _}, &1))

    # A block element, in every mode.
    blocks = wheres(visual(Inline, "block"), :table)
    assert [{_, {:block_element, "div" <> _}} | _] = blocks
    assert blocks |> Enum.map(fn {{_, _, mode}, _} -> mode end) |> Enum.uniq() |> length() == 4

    # Elements inside an <svg> are the SVG's own, so its <rect> and <desc> are no block.
    refute Enum.any?(whats(visual(Inline, "none"), :table))

    for finding <- visual(Inline, "tab_stop") ++ visual(Inline, "block") do
      assert Conformance.format(finding) =~ ~r/inline component/
    end
  end

  @tag verifies: "inline-block-unchanged"
  test "inline-block-unchanged: a component not declared inline still needs its table and its one tab stop" do
    assert {:ok, %{inline: false}} = Macaw.Component.info(Block)
    findings = visual(Block, "none")
    assert :no_table in whats(findings, :table)
    assert {:tab_stops, 0} in whats(findings, :tab_stop)

    # The block rule reads only the live render, as before.
    assert findings |> wheres(:table) |> Enum.all?(fn {{_, _, mode}, _} -> mode == :live end)
  end
end
