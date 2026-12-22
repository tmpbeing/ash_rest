# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

# Adapted from ash_json_api (MIT), https://github.com/ash-project/ash_json_api
defmodule AshRest.Domain.Transformers.SetBaseRoutes do
  @moduledoc """
  Replaces every `base_route` of a domain with its routes, setting their `resource`
  and prepending the base path.

  It does not read the resources, which may not be compiled yet. What depends on them
  (`name` and `action_type`) is completed by `AshRest.Domain.Info.routes/1`.
  """
  use Spark.Dsl.Transformer

  alias AshRest.Domain.BaseRoute
  alias AshRest.Resource.Transformers.SetRouteDefaults
  alias Spark.Dsl.Transformer

  @routes_path [:rest, :routes]

  @impl true
  def transform(dsl) do
    module = Transformer.get_persisted(dsl, :module)
    base_routes = Transformer.get_entities(dsl, @routes_path)

    case Enum.find(base_routes, &(not String.starts_with?(&1.route, "/"))) do
      nil ->
        dsl =
          Enum.reduce(
            base_routes,
            dsl,
            &Transformer.remove_entity(&2, @routes_path, fn e -> e == &1 end)
          )

        {:ok,
         base_routes
         |> Enum.flat_map(&flatten/1)
         |> Enum.reduce(dsl, &Transformer.add_entity(&2, @routes_path, &1, type: :append))}

      base_route ->
        {:error,
         Spark.Error.DslError.exception(
           module: module,
           path: [:rest, :routes, :base_route],
           location: Spark.Dsl.Entity.anno(base_route),
           message:
             "The path of a `base_route` must start with \"/\", got: #{inspect(base_route.route)}"
         )}
    end
  end

  defp flatten(%BaseRoute{route: base, resource: resource, routes: routes}) do
    Enum.map(routes, fn route ->
      %{route | resource: resource, route: SetRouteDefaults.full_path(base, route)}
    end)
  end
end
