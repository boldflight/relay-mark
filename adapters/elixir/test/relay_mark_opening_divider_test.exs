defmodule RelayMark.OpeningDividerTest do
  use ExUnit.Case, async: true

  @fixture "../../../spec/relaymark/collaboration/fixtures/opening-divider.json"
           |> Path.expand(__DIR__)
           |> File.read!()
           |> Jason.decode!()

  # Bug caught: an agent reads a paper that opens with a divider, changes a word
  # and writes it back; the text up to the next divider is refused as frontmatter.
  for %{"name" => name} = item <- @fixture["cases"] do
    test "a body that opens with a divider reads back: #{name}" do
      item = unquote(Macro.escape(item))

      assert {:ok, ast} =
               RelayMark.parse_document(item["markdown"], namespace: "opening-divider")

      assert Enum.map(ast["blocks"], & &1["type"]) == item["blocks"]

      assert RelayMark.project_document_markdown(ast) ==
               {:ok, item["projected"] || item["markdown"]}
    end
  end
end
