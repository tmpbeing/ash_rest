# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

# Adapted from ash_json_api (MIT), https://github.com/ash-project/ash_json_api
defmodule AshRest.Domain.BaseRoute do
  @moduledoc """
  A `base_route` block of a domain's `rest.routes` section.

  `AshRest.Domain.Transformers.SetBaseRoutes` replaces it with its routes at compile
  time. Read them with `AshRest.Domain.Info.routes/1`.
  """

  @type t :: %__MODULE__{
          route: String.t(),
          resource: module(),
          routes: [AshRest.Resource.Route.t()],
          __spark_metadata__: term()
        }

  defstruct [:route, :resource, routes: [], __spark_metadata__: nil]
end
