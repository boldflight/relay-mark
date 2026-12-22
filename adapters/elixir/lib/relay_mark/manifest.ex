defmodule RelayMark.Manifest do
  @moduledoc "RelayMark projection manifest struct."

  defstruct type: "relaymark.manifest",
            actions: [],
            mentions: [],
            references: [],
            forms: [],
            sources: [],
            claims: [],
            comparisons: [],
            entity_references: [],
            property_sheets: [],
            data_views: [],
            layouts: [],
            capabilities: [],
            diagnostics: []

  @type t :: %__MODULE__{
          type: String.t(),
          actions: [RelayMark.Manifest.Action.t()],
          mentions: [RelayMark.Manifest.Mention.t()],
          references: [RelayMark.Manifest.Reference.t()],
          forms: [RelayMark.Manifest.FormQuestion.t()],
          sources: [RelayMark.Manifest.Source.t()],
          claims: [RelayMark.Manifest.Claim.t()],
          comparisons: [RelayMark.Manifest.Comparison.t()],
          entity_references: [RelayMark.Manifest.EntityReference.t()],
          property_sheets: [RelayMark.Manifest.PropertySheet.t()],
          data_views: [RelayMark.Manifest.DataView.t()],
          layouts: [RelayMark.Manifest.Layout.t()],
          capabilities: [RelayMark.Manifest.Capability.t()],
          diagnostics: [map()]
        }

  @spec from_map(map()) :: t()
  def from_map(map) do
    if Map.has_key?(map, "version"),
      do: raise(ArgumentError, "Independent RelayMark counters are obsolete")

    %__MODULE__{
      type: Map.fetch!(map, "type"),
      actions: Enum.map(Map.get(map, "actions", []), &RelayMark.Manifest.Action.from_map/1),
      mentions: Enum.map(Map.get(map, "mentions", []), &RelayMark.Manifest.Mention.from_map/1),
      references:
        Enum.map(Map.get(map, "references", []), &RelayMark.Manifest.Reference.from_map/1),
      forms: Enum.map(Map.get(map, "forms", []), &RelayMark.Manifest.FormQuestion.from_map/1),
      sources: Enum.map(Map.get(map, "sources", []), &RelayMark.Manifest.Source.from_map/1),
      claims: Enum.map(Map.get(map, "claims", []), &RelayMark.Manifest.Claim.from_map/1),
      comparisons:
        Enum.map(Map.get(map, "comparisons", []), &RelayMark.Manifest.Comparison.from_map/1),
      entity_references:
        Enum.map(
          Map.get(map, "entity_references", []),
          &RelayMark.Manifest.EntityReference.from_map/1
        ),
      property_sheets:
        Enum.map(
          Map.get(map, "property_sheets", []),
          &RelayMark.Manifest.PropertySheet.from_map/1
        ),
      data_views:
        Enum.map(Map.get(map, "data_views", []), &RelayMark.Manifest.DataView.from_map/1),
      layouts: Enum.map(Map.get(map, "layouts", []), &RelayMark.Manifest.Layout.from_map/1),
      capabilities:
        Enum.map(Map.get(map, "capabilities", []), &RelayMark.Manifest.Capability.from_map/1),
      diagnostics: Map.get(map, "diagnostics", [])
    }
  end
end

defmodule RelayMark.Manifest.EntityReference do
  @moduledoc "Portable entity-reference projection without resolved entity fields."
  defstruct [:block_id, :id, :label, :projection]

  @type t :: %__MODULE__{
          block_id: String.t(),
          id: String.t(),
          label: String.t() | nil,
          projection: String.t()
        }
  def from_map(map),
    do:
      struct!(__MODULE__,
        block_id: map["block_id"],
        id: map["id"],
        label: map["label"],
        projection: map["projection"]
      )
end

defmodule RelayMark.Manifest.PropertySheet do
  @moduledoc "Portable schema-binding projection. Values remain host-owned."
  defstruct [:block_id, :binding, :title, :presentation, fields: []]

  @type t :: %__MODULE__{
          block_id: String.t(),
          binding: String.t(),
          title: String.t() | nil,
          presentation: String.t(),
          fields: [String.t()]
        }
  def from_map(map),
    do:
      struct!(__MODULE__,
        block_id: map["block_id"],
        binding: map["binding"],
        title: map["title"],
        presentation: map["presentation"],
        fields: map["fields"] || []
      )
end

defmodule RelayMark.Manifest.DataView do
  @moduledoc "Portable host-read-model binding projection."
  defstruct [
    :block_id,
    :source,
    :projection,
    :filter,
    :group,
    :limit,
    :title,
    columns: [],
    sort: []
  ]

  @type t :: %__MODULE__{
          block_id: String.t(),
          source: String.t(),
          projection: String.t(),
          filter: map() | nil,
          group: String.t() | nil,
          limit: pos_integer() | nil,
          title: String.t() | nil,
          columns: [String.t()],
          sort: [String.t()]
        }
  def from_map(map),
    do:
      struct!(__MODULE__,
        block_id: map["block_id"],
        source: map["source"],
        projection: map["projection"],
        filter: map["filter"],
        group: map["group"],
        limit: map["limit"],
        title: map["title"],
        columns: map["columns"] || [],
        sort: map["sort"] || []
      )
end

defmodule RelayMark.Manifest.Layout do
  @moduledoc "Portable layout-hint projection."
  defstruct [:block_id, :mode, :columns, :label, :style]

  @type t :: %__MODULE__{
          block_id: String.t(),
          mode: String.t(),
          columns: pos_integer() | nil,
          label: String.t() | nil,
          style: String.t() | nil
        }
  def from_map(map),
    do:
      struct!(__MODULE__,
        block_id: map["block_id"],
        mode: map["mode"],
        columns: map["columns"],
        label: map["label"],
        style: map["style"]
      )
end

defmodule RelayMark.Manifest.Capability do
  @moduledoc "Registry-owned renderer capability requirement and fallback."
  defstruct [:block_id, :id, :fallback]
  @type t :: %__MODULE__{block_id: String.t(), id: String.t(), fallback: String.t()}
  def from_map(map),
    do: struct!(__MODULE__, block_id: map["block_id"], id: map["id"], fallback: map["fallback"])
end

defmodule RelayMark.Manifest.Reference do
  @moduledoc "Inline Relay reference projection."

  defstruct block_id: nil,
            type: nil,
            id: nil,
            label: nil,
            href: nil

  @type t :: %__MODULE__{
          block_id: String.t(),
          type: String.t(),
          id: String.t() | nil,
          label: String.t() | nil,
          href: String.t() | nil
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      type: Map.fetch!(map, "type"),
      id: Map.get(map, "id"),
      label: Map.get(map, "label"),
      href: Map.get(map, "href")
    }
  end
end

defmodule RelayMark.Manifest.Action do
  @moduledoc "Reviewable action projection."

  defstruct block_id: nil,
            proposal_id: nil,
            proposal_record_id: nil,
            proposal_revision: nil,
            action: nil,
            args: %{},
            target: nil,
            destination: nil,
            visibility: nil,
            review: nil,
            decision_id: nil,
            execution_id: nil,
            undo_id: nil,
            evidence_refs: []

  @type t :: %__MODULE__{
          block_id: String.t(),
          proposal_id: String.t() | nil,
          proposal_record_id: String.t() | nil,
          proposal_revision: pos_integer() | nil,
          action: String.t(),
          args: map(),
          target: String.t() | nil,
          destination: String.t() | nil,
          visibility: String.t() | nil,
          review: String.t(),
          decision_id: String.t() | nil,
          execution_id: String.t() | nil,
          undo_id: String.t() | nil,
          evidence_refs: [String.t()]
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      proposal_id: Map.get(map, "proposal_id"),
      proposal_record_id: Map.get(map, "proposal_record_id"),
      proposal_revision: Map.get(map, "proposal_revision"),
      action: Map.fetch!(map, "action"),
      args: Map.get(map, "args", %{}),
      target: Map.get(map, "target"),
      destination: Map.get(map, "destination"),
      visibility: Map.get(map, "visibility"),
      review: Map.fetch!(map, "review"),
      decision_id: Map.get(map, "decision_id"),
      execution_id: Map.get(map, "execution_id"),
      undo_id: Map.get(map, "undo_id"),
      evidence_refs: Map.get(map, "evidence_refs", [])
    }
  end
end

defmodule RelayMark.Manifest.Mention do
  @moduledoc "Mention projection."

  defstruct block_id: nil,
            kind: nil,
            id: nil,
            label: nil

  @type t :: %__MODULE__{
          block_id: String.t(),
          kind: String.t(),
          id: String.t() | nil,
          label: String.t()
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      kind: Map.fetch!(map, "kind"),
      id: Map.get(map, "id"),
      label: Map.fetch!(map, "label")
    }
  end
end

defmodule RelayMark.Manifest.FormQuestion do
  @moduledoc "Form question projection."

  defstruct block_id: nil,
            key: nil,
            label: nil,
            field_type: nil,
            required: false,
            options: []

  @type t :: %__MODULE__{
          block_id: String.t(),
          key: String.t(),
          label: String.t(),
          field_type: String.t(),
          required: boolean(),
          options: [String.t()]
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      key: Map.fetch!(map, "key"),
      label: Map.fetch!(map, "label"),
      field_type: Map.fetch!(map, "field_type"),
      required: Map.get(map, "required", false),
      options: Map.get(map, "options", [])
    }
  end
end

defmodule RelayMark.Manifest.Source do
  @moduledoc "Source projection."

  defstruct block_id: nil,
            kind: nil,
            evidence_id: nil,
            source_id: nil,
            source_type: nil,
            source_revision: nil,
            selector: nil,
            scope: nil,
            bundle_revision: nil,
            source_hash: nil,
            start: nil,
            end: nil,
            uri: nil,
            label: nil,
            excerpt: nil,
            scripture_release: nil

  @type t :: %__MODULE__{
          block_id: String.t(),
          kind: String.t(),
          evidence_id: String.t() | nil,
          source_id: String.t() | nil,
          source_type: String.t() | nil,
          source_revision: String.t() | nil,
          selector: map() | nil,
          scope: String.t() | nil,
          bundle_revision: non_neg_integer() | nil,
          source_hash: String.t() | nil,
          start: String.t() | nil,
          end: String.t() | nil,
          uri: String.t() | nil,
          label: String.t() | nil,
          excerpt: String.t() | nil,
          scripture_release: RelayMark.Scripture.Release.t() | nil
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      kind: Map.fetch!(map, "kind"),
      evidence_id: Map.get(map, "evidence_id"),
      source_id: Map.get(map, "source_id"),
      source_type: Map.get(map, "source_type"),
      source_revision: Map.get(map, "source_revision"),
      selector: Map.get(map, "selector"),
      scope: Map.get(map, "scope"),
      bundle_revision: Map.get(map, "bundle_revision"),
      source_hash: Map.get(map, "source_hash"),
      start: Map.get(map, "start"),
      end: Map.get(map, "end"),
      uri: Map.get(map, "uri"),
      label: Map.get(map, "label"),
      excerpt: Map.get(map, "excerpt"),
      scripture_release:
        case Map.get(map, "scripture_release") do
          nil -> nil
          release -> RelayMark.Scripture.Release.from_map(release)
        end
    }
  end
end

defmodule RelayMark.Manifest.Claim do
  @moduledoc "Evidence-backed research claim projection."

  defstruct block_id: nil,
            key: nil,
            subject: nil,
            status: nil,
            confidence: nil,
            evidence_refs: [],
            text: nil

  @type t :: %__MODULE__{
          block_id: String.t(),
          key: String.t(),
          subject: String.t() | nil,
          status: String.t(),
          confidence: number() | nil,
          evidence_refs: [String.t()],
          text: String.t()
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      key: Map.fetch!(map, "key"),
      subject: Map.get(map, "subject"),
      status: Map.fetch!(map, "status"),
      confidence: Map.get(map, "confidence"),
      evidence_refs: Map.get(map, "evidence_refs", []),
      text: Map.fetch!(map, "text")
    }
  end
end

defmodule RelayMark.Manifest.Comparison do
  @moduledoc "Structured research comparison projection."

  defstruct block_id: nil,
            title: nil,
            subjects: [],
            criteria: [],
            values: %{},
            preferred: nil,
            layout: nil,
            evidence_refs: [],
            summary: nil

  @type t :: %__MODULE__{
          block_id: String.t(),
          title: String.t() | nil,
          subjects: [String.t()],
          criteria: [String.t()],
          values: map(),
          preferred: String.t() | nil,
          layout: String.t(),
          evidence_refs: [String.t()],
          summary: String.t()
        }

  def from_map(map) do
    %__MODULE__{
      block_id: Map.fetch!(map, "block_id"),
      title: Map.get(map, "title"),
      subjects: Map.get(map, "subjects", []),
      criteria: Map.get(map, "criteria", []),
      values: Map.get(map, "values", %{}),
      preferred: Map.get(map, "preferred"),
      layout: Map.fetch!(map, "layout"),
      evidence_refs: Map.get(map, "evidence_refs", []),
      summary: Map.fetch!(map, "summary")
    }
  end
end
