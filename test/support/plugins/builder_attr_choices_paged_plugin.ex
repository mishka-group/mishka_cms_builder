# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderAttrChoicesPagedPlugin do
  @moduledoc """
  An extension with a long list that reads only what is asked, as `builder:attr:choices` allows: the
  source `acme:products` holds forty products, `Product 40` newest, and the answer keeps the asked
  `:values`, matches the `:query` and stops at the `:limit`, as a database read would.
  """
  use MishkaInstaller.Event.Hook, event: "builder:attr:choices"

  @products for n <- 40..1//-1, do: %{value: "product-#{n}", label: "Product #{n}"}

  @impl true
  def call(%{source: "acme:products", site_id: site_id} = payload) when is_binary(site_id) do
    query = payload |> Map.get(:query, "") |> String.downcase()

    choices =
      @products
      |> Enum.filter(
        &(asked?(&1, payload[:values]) and String.contains?(String.downcase(&1.label), query))
      )
      |> Enum.take(Map.get(payload, :limit, 200))

    {:reply, %{payload | choices: payload.choices ++ choices}}
  end

  def call(payload), do: {:reply, payload}

  defp asked?(_product, nil), do: true
  defp asked?(%{value: value}, values), do: value in values
end
