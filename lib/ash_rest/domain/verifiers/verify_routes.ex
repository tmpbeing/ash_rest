# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

defmodule AshRest.Domain.Verifiers.VerifyRoutes do
  @moduledoc """
  Verifies the routes declared in a domain.

    * their resource belongs to the domain and uses the `AshRest` extension
    * they pass the checks of routes declared in a resource: actions, relationships,
      primary key and `parameter_descriptions`
    * they do not overlap any other route of the domain, including those declared in
      its resources, and their names are unique per resource
  """
  use Spark.Dsl.Verifier

  alias AshRest.Resource.Info
  alias AshRest.Resource.Verifiers.VerifyActions
  alias AshRest.Resource.Verifiers.VerifyNoOverlappingRoutes
  alias AshRest.Resource.Verifiers.VerifyOpenApi
  alias AshRest.Resource.Verifiers.VerifyPrimaryKey
  alias Spark.Dsl.Verifier

  @impl true
  def verify(dsl) do
    module = Verifier.get_persisted(dsl, :module)
    resources = Ash.Domain.Info.resources(dsl)

    by_resource =
      dsl
      |> Verifier.get_entities([:rest, :routes])
      |> Enum.group_by(& &1.resource)

    case Enum.flat_map(by_resource, &resource_errors(&1, module, resources)) do
      [] -> verify_routes(dsl, module, resources)
      errors -> {:error, errors}
    end
  end

  defp resource_errors({resource, [route | _]}, module, resources) do
    cond do
      resource not in resources ->
        [
          error(
            module,
            route,
            "#{inspect(resource)} has routes in #{inspect(module)}, but it is not one of its `resources`."
          )
        ]

      not Info.rest_extension?(resource) ->
        [
          error(
            module,
            route,
            "#{inspect(resource)} has routes in #{inspect(module)}, but it does not use the `AshRest` extension. " <>
              "Add `extensions: [AshRest]` to the resource."
          )
        ]

      true ->
        []
    end
  end

  defp verify_routes(dsl, module, resources) do
    domain_routes = AshRest.Domain.Info.routes(dsl)

    resource_routes =
      resources |> Enum.filter(&Info.rest_extension?/1) |> Enum.flat_map(&Info.routes/1)

    route_errors =
      domain_routes
      |> Enum.group_by(& &1.resource)
      |> Enum.flat_map(fn {resource, routes} ->
        VerifyActions.errors(resource, resource, routes, module) ++
          VerifyPrimaryKey.errors(resource, resource, routes, module)
      end)

    errors =
      route_errors ++
        VerifyOpenApi.parameter_errors(domain_routes, module) ++
        VerifyNoOverlappingRoutes.errors(domain_routes, module, resource_routes)

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp error(module, route, message) do
    Spark.Error.DslError.exception(
      module: module,
      path: [:rest, :routes],
      location: Spark.Dsl.Entity.anno(route),
      message: message
    )
  end
end
