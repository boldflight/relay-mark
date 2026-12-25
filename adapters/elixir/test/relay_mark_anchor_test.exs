defmodule RelayMark.AnchorTest do
  use ExUnit.Case, async: true

  @fixtures Path.expand("../../../spec/relaymark/annotations", __DIR__)

  # The shared cases through the NIF, so the server answers as every client does.
  for file <- ~w(anchors-v1.json layer-order-v1.json schemas-v1.json),
      item <-
        @fixtures |> Path.join(file) |> File.read!() |> Jason.decode!() |> Map.fetch!("cases") do
    @item item
    test "#{item["job"]}: #{item["name"]}" do
      item = @item
      actual = RelayMark.Engine.json(item["job"], item["input"], item["options"] || %{})

      case item do
        %{"expected_error" => refusal} ->
          assert actual == {:error, refusal}

        %{"expected" => expected} ->
          assert {:ok, answer} = actual
          assert answer == expected
      end
    end
  end

  test "an annotation with a broken anchor is refused" do
    annotation = %{
      "type" => "relaymark.annotation",
      "id" => "mark-1",
      "kind" => "highlight",
      "anchor" => %{"type" => "relaymark.anchor", "source" => %{"kind" => "document"}}
    }

    assert {:error, [diagnostic]} = RelayMark.Anchor.validate_annotation(annotation)
    assert diagnostic["code"] == "relaymark.anchor.schema.invalid"
  end
end
