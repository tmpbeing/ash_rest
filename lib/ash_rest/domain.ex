# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

# Adapted from ash_json_api (MIT), https://github.com/ash-project/ash_json_api
defmodule AshRest.Domain do
  @base_route %Spark.Dsl.Entity{
    name: :base_route,
    target: AshRest.Domain.BaseRoute,
    describe: """
    The routes of one resource under a path prefix. The contained routes are the ones of
    the resource extension, with paths relative to the prefix.
    """,
    examples: [
      """
      base_route "/posts", MyApp.Blog.Post do
        get :read
        index :read
        route :post, "/:id/publish", :publish
      end
      """
    ],
    args: [:route, :resource],
    schema: [
      route: [
        type: :string,
        required: true,
        doc: "The path prefix of the contained routes, e.g. `\"/posts\"`. Must start with `/`."
      ],
      resource: [
        type: {:spark, Ash.Resource},
        required: true,
        doc: "The resource of the contained routes. It must use the `AshRest` extension."
      ]
    ],
    entities: [routes: AshRest.route_entities()]
  }

  @routes %Spark.Dsl.Section{
    name: :routes,
    describe: "The routes exposed for the domain's resources.",
    examples: [
      """
      routes do
        base_route "/posts", MyApp.Blog.Post do
          get :read
          index :read
        end
      end
      """
    ],
    entities: [@base_route]
  }

  @rest %Spark.Dsl.Section{
    name: :rest,
    describe: "The routes of the domain and domain-wide options for the REST API.",
    examples: [
      """
      rest do
        error_handler MyApp.RestErrorHandler
        show_raised_errors? false

        routes do
          base_route "/posts", MyApp.Blog.Post do
            get :read
            index :read
          end
        end
      end
      """
    ],
    sections: [@routes],
    schema: [
      error_handler: [
        type: {:or, [{:behaviour, AshRpc.ErrorHandler}, :mfa]},
        doc: """
        Transforms errors before they are sent to the client. Either a module implementing
        `AshRpc.ErrorHandler` (called as `handle_error(error, context)`), or `{module, function, args}`
        applied as `apply(module, function, [error, context | args])`. Receives the ash_rpc error
        map and returns a map, or `nil` to drop the error.
        """
      ],
      show_raised_errors?: [
        type: :boolean,
        default: false,
        doc:
          "Whether to show the details of *raised* errors to clients. When false they are replaced by a generic error."
      ]
    ]
  }

  @moduledoc """
  The domain extension for AshRest, holding routes and domain-wide options.

      use Ash.Domain, extensions: [AshRest.Domain]

      rest do
        error_handler MyApp.RestErrorHandler

        routes do
          base_route "/posts", MyApp.Blog.Post do
            get :read
            index :read
          end
        end
      end

  The resources of the routes need the `AshRest` extension. Their `type`, `includes` and
  renames stay in their own `rest` section.

  Use `AshRest.Domain.Info` to read the configuration.
  """

  use Spark.Dsl.Extension,
    sections: [@rest],
    transformers: [AshRest.Domain.Transformers.SetBaseRoutes],
    verifiers: [AshRest.Domain.Verifiers.VerifyRoutes]
end
