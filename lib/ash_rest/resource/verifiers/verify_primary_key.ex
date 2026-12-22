# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

defmodule AshRest.Resource.Verifiers.VerifyPrimaryKey do
  @moduledoc """
  Verifies that a resource with `get`, `patch`, `delete` or `related` routes has
  exactly one primary key attribute, which those routes address as `:id`.
  Composite primary keys are not supported.
  """
  use Spark.Dsl.Verifier

  alias AshRest.Resource.Verifiers.VerifyActions
  alias Spark.Dsl.Verifier

  @keyed_route_types [:get, :patch, :delete, :related]

  @impl true
  def verify(dsl) do
    module = Verifier.get_persisted(dsl, :module)

    case errors(dsl, module, Verifier.get_entities(dsl, [:rest, :routes]), module) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  @doc false
  # `resource` is a module or its DSL state, `declared_in` the module holding the routes.
  @spec errors(module() | Spark.Dsl.t(), module(), [AshRest.Resource.Route.t()], module()) ::
          [Exception.t()]
  def errors(resource, resource_module, routes, declared_in) do
    keyed_routes = Enum.filter(routes, &(&1.type in @keyed_route_types))

    case {keyed_routes, Ash.Resource.Info.primary_key(resource)} do
      {[], _} ->
        []

      {_, [_key]} ->
        []

      {[route | _] = routes, keys} ->
        problem =
          case keys do
            [] -> "#{inspect(resource_module)} has no primary key"
            keys -> "#{inspect(resource_module)} has a composite primary key #{inspect(keys)}"
          end

        [
          Spark.Error.DslError.exception(
            module: declared_in,
            path: [:rest, :routes],
            location: Spark.Dsl.Entity.anno(route),
            message: """
            #{problem}, but AshRest needs exactly one primary key attribute for routes that address a single record:

            #{Enum.map_join(routes, "\n", &("  * " <> VerifyActions.describe(&1)))}

            Composite primary keys are not supported.
            """
          )
        ]
    end
  end
end
