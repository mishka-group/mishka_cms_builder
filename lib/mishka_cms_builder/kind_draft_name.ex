# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.KindDraftName do
  @moduledoc """
  "Save a named draft" of an editor kind: the Gervaz form that asks for the name
  (`MishkaCmsBuilderWeb.Live.KindPublish.DraftWindow`).

  It keeps nothing, as `MishkaCmsBuilder.SeoSettings` keeps nothing of its own: the resource has
  no data layer and its `:name` create only checks the name (1 to 60 letters, trimmed). The input
  stops at 60 (`maxlength`) and the window counts the letters typed. Gervaz
  tells the builder page it was sent (`{:form_saved, :create, record}`), and the page saves the
  draft through the kind (`MishkaCmsBuilderWeb.Live.KindPublish.save_draft/3`), so a refusal, a
  name already taken and the plugin gates are the editor's, said in the window.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    extensions: [MishkaGervaz.Resource]

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  @type t :: %__MODULE__{}

  mishka_gervaz do
    form do
      identity do
        name :kind_draft_name
      end

      source do
        actions do
          create :name
          read :read
        end

        access :update, false
      end

      fields do
        field :name, :text do
          required true
          max_length 60

          ui do
            label fn -> dgettext("mishka_gervaz", "Name of the draft") end
            placeholder fn -> dgettext("mishka_gervaz", "Before the loop") end

            description fn ->
              dgettext(
                "mishka_gervaz",
                "At most 60 characters. The working draft stays as it is; this keeps a copy you can open later."
              )
            end
          end
        end
      end

      submit do
        create do
          label fn -> dgettext("mishka_gervaz", "Save the draft") end
          loading_label fn -> dgettext("mishka_gervaz", "Saving…") end
        end
      end
    end
  end

  actions do
    defaults [:read]

    create :name do
      description "Checks the name of a named draft; nothing is kept."
      accept [:name]
      manual MishkaCmsBuilder.KindDraftName.Kept
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :name, :string do
      allow_nil? false
      public? true
      constraints max_length: 60, trim?: true, allow_empty?: false
    end
  end
end

defmodule MishkaCmsBuilder.KindDraftName.Kept do
  @moduledoc "The create of `MishkaCmsBuilder.KindDraftName`: it answers the name and keeps nothing."
  use Ash.Resource.ManualCreate

  @impl true
  def create(changeset, _opts, _context) do
    name = Ash.Changeset.get_attribute(changeset, :name)
    {:ok, struct(changeset.resource, %{id: Ash.UUID.generate(), name: name})}
  end
end
