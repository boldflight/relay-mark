defmodule RelayMark.ReadingTest do
  use ExUnit.Case, async: true

  @spec_root Path.expand("../../../spec/relaymark", __DIR__)
  @marks @spec_root
         |> Path.join("collaboration/fixtures/reading-marks.json")
         |> File.read!()
         |> Jason.decode!()

  test "small capitals and red letters round-trip through the Yjs snapshot, render marked and leave only the words in Markdown" do
    ast = @marks["ast"]
    assert {:ok, snapshot} = RelayMark.DocumentXML.from_document(ast)

    [%{"children" => [%{"delta" => runs}]}] = snapshot["children"]

    assert Enum.map(runs, & &1["attributes"]) == [
             %{},
             %{"small_caps" => %{}},
             %{},
             %{"bold" => %{}, "red_letter" => %{}},
             %{"red_letter" => %{}}
           ]

    assert {:ok, ^ast} = RelayMark.DocumentXML.to_document(snapshot)
    assert RelayMark.render_document(ast) == {:ok, @marks["html"]}
    assert RelayMark.project_document_markdown(ast) == {:ok, @marks["markdown"]}
  end

  # The shared cases through the NIF, so the server names the same verses and
  # notes, at the same places, as every client does.
  for item <-
        @spec_root
        |> Path.join("reading/long-form-v1.json")
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("cases") do
    @item item
    test "reading outline: #{item["name"]}" do
      assert RelayMark.Anchor.reading_outline(@item["input"]) == {:ok, @item["expected"]}
    end
  end
end
