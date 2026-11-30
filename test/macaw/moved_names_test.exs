defmodule Macaw.MovedNamesTest do
  # Each module is named where it lives since the package split (spec/00 §2, macaw#478):
  # the old names would compile against no dependency, so one left in a test's support or
  # a doc example is caught here before a reader meets it.
  use ExUnit.Case, async: true

  @moved ~r/Macaw\.Layers\.(Names|Vocabulary|Fault|Version|Digest|Callback)\b|Macaw\.Layers\.Document\.(digest|encode)|Macaw\.Data\.(Unit|Quantity|Format)\b/

  @tag verifies: "component-dependencies-moved"
  test "no file under lib/ or test/ names a module the package split moved" do
    named =
      for file <- Path.wildcard("{lib,test}/**/*.{ex,exs}"),
          file != __ENV__.file |> Path.relative_to_cwd(),
          {line, n} <- file |> File.read!() |> String.split("\n") |> Enum.with_index(1),
          Regex.match?(@moved, line),
          do: "#{file}:#{n}"

    assert named == []
  end
end
