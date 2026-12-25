# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.KindReading do
  @moduledoc """
  An editor kind's document read by its own `problems/2` and `marks/2`, with a document the kind
  cannot read told as a sentence.

  Both run at every mount of a page over the session's document, so a kind that raises on one
  would close the editor for everybody until the session ends. The kind is another package's code
  and its document is what a person or an agent wrote, so no check here can say beforehand that it
  will raise. `problems/3` therefore answers `:error` instead:

    * `MishkaCmsBuilder.DocumentSession.apply_ops/4` takes no document from code or from an agent
      that the kind cannot read (`readable/3`), and the session stays as it was;
    * a page whose session holds one all the same opens, and its Audit has one finding that stops
      a publish, with the fix "Take the last saved draft" (`taken_back/1`).

  Telemetry: `[:mishka_cms, :builder, :kind, :unreadable]` (measurements: `count`; metadata:
  `kind`, `callback`, `error`, the exception's module). The log has the same, never the document.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  require Logger

  alias MishkaCmsCore.Builder.Kind.Info

  @rule "unreadable"

  @doc "The kind's `problems/2` for `document`, plain data, or `:error` when the kind raises on it."
  @spec problems(module(), term(), map()) :: {:ok, [map()]} | :error
  def problems(kind, document, ctx), do: read(kind, :problems, [document, ctx])

  @doc "The kind's `marks/2` for `document`; none when it draws none, or raises on it."
  @spec marks(module(), term(), map()) :: map()
  def marks(kind, document, ctx) do
    with true <- Info.marks?(kind),
         {:ok, marks} <- read(kind, :marks, [document, ctx]) do
      marks
    else
      _none -> %{}
    end
  end

  @doc "`:ok` when the kind reads `document`, else the sentence that refuses it."
  @spec readable(module(), term(), map()) :: :ok | {:error, String.t()}
  def readable(kind, document, ctx) do
    case problems(kind, document, ctx) do
      {:ok, _problems} ->
        :ok

      :error ->
        {:error,
         gettext(
           "This cannot be read: a value in it is not written the way it must be. Nothing was changed."
         )}
    end
  end

  @doc "The finding of a document its kind cannot read."
  @spec finding() :: map()
  def finding do
    %{
      rule: @rule,
      level: :error,
      message:
        gettext("This draft cannot be checked: a value in it is not written the way it must be."),
      suggestion:
        gettext("Undo the last change, mend it in the code, or take the last saved draft."),
      fixes: [
        %{
          fix: "saved",
          label: gettext("Take the last saved draft"),
          run: {__MODULE__, :taken_back}
        }
      ]
    }
  end

  @doc "The fix of `finding/0`: the document the record holds, in place of the session's."
  @spec taken_back(map()) :: {:ops, [map()], String.t()} | {:error, term()}
  def taken_back(%{kind: kind, ctx: ctx}) do
    case Info.editor_document!(kind).load(ctx) do
      {:ok, %{document: document}} ->
        {:ops, [%{"kind" => "replace", "graph" => document}],
         gettext("Took the last saved draft")}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp read(kind, callback, args) do
    {:ok, kind |> Info.editor_document!() |> apply(callback, args)}
  rescue
    error ->
      told(kind, callback, error.__struct__)
      :error
  end

  defp told(kind, callback, error) do
    Logger.error(
      "[Builder] #{inspect(kind)}'s #{callback}/2 raised #{inspect(error)} on a document"
    )

    :telemetry.execute([:mishka_cms, :builder, :kind, :unreadable], %{count: 1}, %{
      kind: kind,
      callback: callback,
      error: error
    })
  end
end
