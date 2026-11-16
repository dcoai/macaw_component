# crossing.exs: what a contained value costs to cross from its cell to the page (#55,
# spec/02 §7, "The render projection"). A value holding the scene data of N drawn items is
# built inside a "cell" process and sent to the "page", which receives it. Reported per
# form, the median of the runs: the value's flat size (the words a send copies), the
# reductions both processes spent on the send and the receive, and the milliseconds the
# send took (the copy happens there).
#
#   elixir scripts/crossing.exs            # 2,500 items, then 50,000
#   elixir scripts/crossing.exs 2500 9     # N items, runs
#
# The forms:
#   terms     every item a map of its geometry, class, label and identity, and its
#             rendered segment, all as terms in one list
#   segments  the same items, each rendered segment a binary held apart by key, so a
#             segment of more than 64 bytes crosses by reference
#   binary    the scene's items as one binary as well (term_to_binary), the hit index and
#             the keyboard points left as terms
defmodule Crossing do
  def item(i) do
    x = i * 1.5
    y = :math.sin(i) * 100.0

    %{
      id: "item-#{i}",
      key: {"layer-0", i},
      x: x,
      y: y,
      w: 4.0,
      h: 12.5,
      class: "mw-series-#{rem(i, 8)}",
      label: "Item #{i}: 42.#{rem(i, 100)} ms",
      identity: %{"host" => "host-#{rem(i, 40)}", "t" => 1_700_000_000 + i},
      segment:
        ~s(<rect id="kit-a-item-#{i}" x="#{x}" y="#{y}" width="4" height="12.5" ) <>
          ~s(class="mw-series-#{rem(i, 8)}" data-mw-key="#{i}"/>)
    }
  end

  def value(n, form) do
    items = for i <- 1..n, do: item(i)
    bare = Enum.map(items, &Map.delete(&1, :segment))

    {scene, segments} =
      case form do
        :terms -> {items, nil}
        :segments -> {bare, Map.new(items, &{&1.id, &1.segment})}
        :binary -> {:erlang.term_to_binary(bare), Map.new(items, &{&1.id, &1.segment})}
      end

    %{
      settings: %{"design" => %{"layers" => [%{"kind" => "bar"}]}},
      compiled: %{plot: {0, 0, 640, 400}, scales: %{x: {0, n * 1.5}, y: {-100, 100}}},
      drawing: %{scene: scene, segments: segments},
      hits: for(it <- items, do: {it.x, it.y, it.id}),
      points: for(it <- items, do: {it.x, it.y})
    }
  end

  defp reductions, do: elem(:erlang.process_info(self(), :reductions), 1)

  # One crossing: the cell builds the value, then sends it; the page receives it.
  def once(n, form) do
    page = self()

    spawn(fn ->
      value = value(n, form)
      r0 = reductions()
      t0 = System.monotonic_time(:microsecond)
      send(page, {:value, value})
      t1 = System.monotonic_time(:microsecond)
      r1 = reductions()
      send(page, {:sent, r1 - r0, t1 - t0, :erts_debug.flat_size(value)})
    end)

    # The page's receive; waiting counts no reductions.
    r0 = reductions()

    receive do
      {:value, _value} -> :ok
    end

    received = reductions() - r0

    receive do
      {:sent, sent, us, words} -> {sent + received, us, words}
    end
  end

  def median(list), do: list |> Enum.sort() |> Enum.at(div(length(list), 2))

  def report(n, form, runs) do
    rs = for _ <- 1..runs, do: once(n, form)
    words = rs |> hd() |> elem(2)
    reds = median(Enum.map(rs, &elem(&1, 0)))
    ms = median(Enum.map(rs, &elem(&1, 1))) / 1000

    IO.puts(
      "#{n} items, #{form}: #{words} words, #{reds} reductions, " <>
        "#{:erlang.float_to_binary(ms, decimals: 2)} ms"
    )
  end
end

{ns, runs} =
  case System.argv() do
    [n, runs] -> {[String.to_integer(n)], String.to_integer(runs)}
    [n] -> {[String.to_integer(n)], 9}
    [] -> {[2_500, 50_000], 9}
  end

for n <- ns, form <- [:terms, :segments, :binary], do: Crossing.report(n, form, runs)
