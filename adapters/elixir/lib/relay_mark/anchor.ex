defmodule RelayMark.Anchor do
  @moduledoc """
  Anchors for ink and comments: what a mark is attached to, and where that is now.

  Values are JSON maps with string keys, as the shared contract in
  `spec/relaymark/annotations/README.md` defines them. Nothing here authorizes:
  a host checks access to the document and to the mark first, and never passes
  an anchor to someone who cannot read its source, because the anchor quotes it.
  """

  alias RelayMark.{Diagnostic, Engine, Schema}

  @type anchor :: map()
  @type block :: %{required(String.t()) => String.t() | nil}

  @doc "Every identified block of a canonical document in reading order, as `id` and `text`."
  @spec blocks(map()) :: {:ok, [block()]} | {:error, String.t()}
  def blocks(document), do: Engine.json("anchor_blocks", document)

  @doc """
  A text anchor from `source`, `blocks`, `start`, `end` and, for a living
  document, the Yjs `range` of the same selection.
  """
  @spec capture(map()) :: {:ok, anchor()} | {:error, String.t()}
  def capture(input), do: Engine.json("capture_anchor", input)

  @doc """
  Where `anchor` is now, from the current `source`, its `blocks` and the
  `positions` its Yjs range resolved to. Without `positions` only unchanged
  text in an unchanged block, or enough identical text elsewhere, attaches.
  """
  @spec resolve(map()) :: {:ok, map()} | {:error, String.t()}
  def resolve(input), do: Engine.json("resolve_anchor", input)

  @doc "The one reading order of resolved `annotations` among `blocks`."
  @spec order(map()) :: {:ok, map()} | {:error, String.t()}
  def order(input), do: Engine.json("order_annotations", input)

  @doc """
  The `passages` and `notes` of long-form and reference text, in reading order
  (`spec/relaymark/reading/README.md`). A passage's first and last ranges are
  the `start` and `end` that `capture/1` takes.
  """
  @spec reading_outline(map()) :: {:ok, map()} | {:error, String.t()}
  def reading_outline(document), do: Engine.json("reading_outline", document)

  @doc "Validates an anchor against its JSON Schema."
  @spec validate(term()) :: :ok | {:error, [Diagnostic.t()]}
  def validate(anchor), do: Schema.validate(anchor, :anchor)

  @doc "Validates an ink annotation and its anchor against their JSON Schemas."
  @spec validate_annotation(term()) :: :ok | {:error, [Diagnostic.t()]}
  def validate_annotation(annotation) do
    with :ok <- Schema.validate(annotation, :annotation), do: validate(annotation["anchor"])
  end
end
