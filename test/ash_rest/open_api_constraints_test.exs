# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

defmodule AshRest.OpenApiConstraintsTest do
  use ExUnit.Case, async: true

  @json "application/json"

  defmodule Item do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.OpenApiConstraintsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest]

    rest do
      type "item"
      base "/items"

      routes do
        get :read
        post :create
        route :post, "/:id/restock", :restock
      end
    end

    attributes do
      uuid_primary_key :id

      attribute :name, :string,
        public?: true,
        allow_nil?: false,
        constraints: [min_length: 2, max_length: 40]

      attribute :quantity, :integer, public?: true, constraints: [min: 0, max: 500]
      attribute :weight, :float, public?: true, constraints: [greater_than: 0.0, less_than: 25.5]
      attribute :code, :ci_string, public?: true, constraints: [max_length: 8]

      attribute :tags, {:array, :string},
        public?: true,
        constraints: [min_length: 1, max_length: 5, items: [max_length: 12]]

      attribute :note, :string, public?: true
    end

    actions do
      defaults [:read, create: :*]

      update :restock do
        accept []
        argument :amount, :integer, allow_nil?: false, constraints: [min: 1, max: 100]
        change increment(:quantity, amount: arg(:amount))
      end
    end
  end

  defmodule Widget do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.OpenApiConstraintsTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest]

    rest do
      type "widget"
      base "/widgets"

      routes do
        get :read
      end
    end

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, validate_config_inclusion?: false

    resources do
      resource AshRest.OpenApiConstraintsTest.Item
      resource AshRest.OpenApiConstraintsTest.Widget
    end
  end

  defmodule Router do
    @moduledoc false
    use AshRest.Router, domains: [AshRest.OpenApiConstraintsTest.Domain]
  end

  defmodule AuthenticatedRouter do
    @moduledoc false
    use AshRest.Router,
      domains: [AshRest.OpenApiConstraintsTest.Domain],
      error_responses: [401, {429, "Too many requests: retry after a minute."}, 499]
  end

  setup_all do
    %{spec: AshRest.OpenApi.spec(Router), auth_spec: AshRest.OpenApi.spec(AuthenticatedRouter)}
  end

  defp schema_of(spec, name), do: spec["components"]["schemas"][name]

  defp request_schema(spec, path, method),
    do: spec["paths"][path][method]["requestBody"]["content"][@json]["schema"]

  describe "constraints" do
    test "become JSON Schema keywords on record properties", %{spec: spec} do
      props = schema_of(spec, "Item")["properties"]

      assert props["name"] == %{"type" => "string", "minLength" => 2, "maxLength" => 40}

      assert props["quantity"] == %{
               "type" => ["integer", "null"],
               "minimum" => 0,
               "maximum" => 500
             }

      assert props["weight"] == %{
               "type" => ["number", "null"],
               "exclusiveMinimum" => 0.0,
               "exclusiveMaximum" => 25.5
             }

      assert props["code"] == %{"type" => ["string", "null"], "maxLength" => 8}

      assert %{
               "minItems" => 1,
               "maxItems" => 5,
               "items" => %{"type" => "string", "maxLength" => 12}
             } = props["tags"]

      assert props["note"] == %{"type" => ["string", "null"]}
    end

    test "become JSON Schema keywords on request bodies", %{spec: spec} do
      create = request_schema(spec, "/items", "post")["properties"]
      assert %{"minLength" => 2, "maxLength" => 40} = create["name"]
      assert %{"minimum" => 0, "maximum" => 500} = create["quantity"]

      restock = request_schema(spec, "/items/{id}/restock", "post")["properties"]
      assert restock["amount"] == %{"type" => "integer", "minimum" => 1, "maximum" => 100}
    end

    test "keep the document valid", %{spec: spec} do
      assert %Oaskit.Spec.OpenAPI{} =
               spec |> Oaskit.normalize_spec!() |> Oaskit.SpecValidator.validate!()
    end
  end

  describe "default resource descriptions" do
    test "use the right indefinite article", %{spec: spec} do
      assert schema_of(spec, "Item")["description"] == "An item record."
      assert schema_of(spec, "Widget")["description"] == "A widget record."
    end
  end

  describe "error_responses" do
    test "are documented on every operation", %{auth_spec: spec} do
      operations = for {_path, ops} <- spec["paths"], {_method, op} <- ops, do: op
      assert length(operations) == 4

      for op <- operations do
        assert op["responses"]["401"] == %{"$ref" => "#/components/responses/Unauthorized"}
        assert op["responses"]["429"] == %{"$ref" => "#/components/responses/TooManyRequests"}
        assert op["responses"]["400"] == %{"$ref" => "#/components/responses/BadRequest"}
      end
    end

    test "have components with the error envelope", %{auth_spec: spec} do
      responses = spec["components"]["responses"]

      assert %{
               "description" => "The request is not authenticated: " <> _,
               "content" => %{@json => %{"schema" => %{"$ref" => "#/components/schemas/Error"}}}
             } = responses["Unauthorized"]

      assert responses["TooManyRequests"]["description"] ==
               "Too many requests: retry after a minute."

      # A status without a registered reason phrase still gets a component.
      assert responses["Status499"]["description"] == "HTTP 499 error."

      assert %Oaskit.Spec.OpenAPI{} =
               spec |> Oaskit.normalize_spec!() |> Oaskit.SpecValidator.validate!()
    end

    test "are absent by default", %{spec: spec} do
      refute Map.has_key?(spec["components"]["responses"], "Unauthorized")

      for {_path, ops} <- spec["paths"], {_method, op} <- ops do
        refute Map.has_key?(op["responses"], "401")
      end
    end

    test "reject anything but error statuses" do
      for invalid <- [[200], [{401, :desc}], [:unauthorized], 401] do
        assert_raise ArgumentError, fn -> AshRest.OpenApi.validate_error_responses!(invalid) end
      end
    end
  end

  describe "responses validated with error_responses" do
    test "a 401 sent by a plug in front of the router validates against the document" do
      conn =
        Plug.Test.conn(:get, "/items/#{Ash.UUID.generate()}")
        |> AshRest.Errors.send_error(401, "unauthorized", "Missing API key")
        |> Plug.Conn.put_private(:oaskit, %{operation_id: "item.get"})

      assert %{"error" => %{"status" => 401}} =
               Oaskit.Test.valid_response(AuthenticatedRouter.OpenApi, conn, 401)
    end
  end
end
