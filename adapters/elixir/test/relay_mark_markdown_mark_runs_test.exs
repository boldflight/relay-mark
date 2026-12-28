defmodule RelayMark.MarkdownMarkRunsTest do
  use ExUnit.Case, async: true

  @fixture "../../../spec/relaymark/collaboration/fixtures/markdown-mark-runs.json"
           |> Path.expand(__DIR__)
           |> File.read!()
           |> Jason.decode!()

  # Bug caught: an agent reads a note and writes it back; a bold phrase with
  # code or a reference in it returns with moved, then literal, asterisks.
  for %{"name" => name, "markdown" => markdown} <- @fixture["cases"] ++ @fixture["reference_cells"] do
    test "a body read and written back twice is unchanged: #{name}" do
      markdown = unquote(markdown) <> "\n"

      for _ <- 1..2 do
        assert {:ok, %{document: ast}} = RelayMark.import_source(markdown, namespace: "mark-runs")
        assert RelayMark.project_document_markdown(ast) == {:ok, markdown}
      end
    end
  end
end
