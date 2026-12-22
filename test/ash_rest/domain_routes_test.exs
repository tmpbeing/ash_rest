# SPDX-FileCopyrightText: 2026 ash_rest contributors
#
# SPDX-License-Identifier: MIT

defmodule AshRest.DomainRoutesTest do
  use ExUnit.Case, async: true

  import AshRest.Test

  alias AshRest.Domain.Info

  defmodule Item do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.DomainRoutesTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest]

    ets do
      private? true
    end

    rest do
      field_names title: "headline"
    end

    attributes do
      uuid_primary_key :id
      attribute :title, :string, public?: true
    end

    relationships do
      has_many :parts, AshRest.DomainRoutesTest.Part, public?: true
    end

    actions do
      defaults [:read, :destroy, create: [:title], update: [:title]]

      update :shout do
        require_atomic? false
        change fn changeset, _ -> Ash.Changeset.change_attribute(changeset, :title, "LOUD") end
      end

      read :hidden do
        public? false
      end
    end
  end

  defmodule Part do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.DomainRoutesTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest]

    ets do
      private? true
    end

    rest do
      type "spare"
      base "/parts"

      routes do
        index :read
      end
    end

    attributes do
      uuid_primary_key :id
    end

    relationships do
      belongs_to :item, Item, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Pair do
    @moduledoc false
    use Ash.Resource,
      domain: AshRest.DomainRoutesTest.Domain,
      data_layer: Ash.DataLayer.Ets,
      extensions: [AshRest]

    attributes do
      attribute :first, :string, primary_key?: true, allow_nil?: false, public?: true
      attribute :second, :string, primary_key?: true, allow_nil?: false, public?: true
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Plain do
    @moduledoc false
    use Ash.Resource, domain: AshRest.DomainRoutesTest.Domain, data_layer: Ash.DataLayer.Ets

    attributes do
      uuid_primary_key :id
    end

    actions do
      defaults [:read]
    end
  end

  defmodule Domain do
    @moduledoc false
    use Ash.Domain, extensions: [AshRest.Domain], validate_config_inclusion?: false

    rest do
      routes do
        base_route "/items/", Item do
          get :read
          index :read
          post :create
          patch :update
          delete :destroy
          related :parts, :read
          route :post, "/:id/shout", :shout
        end

        base_route "/parts", Part do
          get :read, name: "one_part"
        end
      end
    end

    resources do
      resource Item
      resource Part
      resource Pair
      resource Plain
    end
  end

  defmodule Router do
    @moduledoc false
    use AshRest.Router, domains: [Domain]
  end

  test "routes get the defaults of routes declared in a resource" do
    assert [
             {Item, :get, "/items/:id", "item.get", :read},
             {Item, :get, "/items", "item.index", :read},
             {Item, :post, "/items", "item.post", :create},
             {Item, :patch, "/items/:id", "item.patch", :update},
             {Item, :delete, "/items/:id", "item.delete", :destroy},
             {Item, :get, "/items/:id/parts", "item.related.parts", :read},
             {Item, :post, "/items/:id/shout", "item.shout", :update},
             {Part, :get, "/parts/:id", "one_part", :read}
           ] ==
             Enum.map(
               Info.routes(Domain),
               &{&1.resource, &1.method, &1.route, &1.name, &1.action_type}
             )
  end

  test "the manifest holds the routes of resources and domains" do
    routes = AshRest.Manifest.routes(Router)

    assert length(routes) == 9
    assert Enum.count(routes, fn {_, resource, _} -> resource == Part end) == 2

    assert Enum.all?(routes, fn {domain, resource, route} ->
             domain == Domain and route.resource == resource
           end)
  end

  test "serves every kind of route" do
    created = Router |> post("/items", %{"headline" => "a"}) |> json()
    assert %{"type" => "item", "headline" => "a", "id" => id} = created

    assert %{"headline" => "a"} = Router |> get("/items/#{id}") |> json()
    assert_list(get(Router, "/items"), 1)
    assert_list(get(Router, "/items/#{id}/parts"), 0)

    assert %{"headline" => "b"} =
             Router |> patch("/items/#{id}", %{"headline" => "b"}) |> json()

    assert %{"headline" => "LOUD"} =
             Router |> post("/items/#{id}/shout", %{}, status: 200) |> json()

    delete(Router, "/items/#{id}")
    Router |> get("/items/#{id}", status: 404) |> assert_error(404, "not_found")
    assert_list(get(Router, "/parts"), 0)
  end

  test "the OpenAPI document describes them" do
    paths = Router |> get("/openapi.json") |> json() |> Map.fetch!("paths")

    assert paths["/items/{id}/shout"]["post"]["operationId"] == "item.shout"
    assert paths["/parts/{id}"]["get"]["tags"] == ["spare"]
  end

  # Each broken domain declares its routes for the resources of `Domain`.
  defp errors(name, routes, resources) do
    code = """
    defmodule AshRest.DomainRoutesTest.#{name} do
      use Ash.Domain,
        extensions: [AshRest.Domain],
        validate_config_inclusion?: false

      alias AshRest.DomainRoutesTest.{Item, Pair, Part, Plain}

      rest do
        routes do
          #{routes}
        end
      end

      resources do
        #{Enum.map_join(resources, "\n", &"resource #{&1}")}
      end
    end
    """

    {:error, errors} =
      code |> compile_dsl() |> AshRest.Domain.Verifiers.VerifyRoutes.verify()

    Enum.map_join(errors, "\n", &Exception.message/1)
  end

  defp compile_dsl(code) do
    parent = self()

    ExUnit.CaptureIO.capture_io(:stderr, fn ->
      [{module, _}] = Code.compile_string(code)
      send(parent, {:dsl, module.spark_dsl_config()})
    end)

    receive do: ({:dsl, dsl} -> dsl)
  end

  describe "verification" do
    test "accepts a valid domain" do
      assert AshRest.Domain.Verifiers.VerifyRoutes.verify(Domain.spark_dsl_config()) == :ok
    end

    test "rejects unknown, private and mistyped actions" do
      message =
        errors(
          "BadActions",
          """
          base_route "/items", Item do
            get :nope
            index :hidden
            post :update
          end
          """,
          ["Item"]
        )

      assert message =~ "Item has no action with that name"
      assert message =~ "which is not `public?`"
      assert message =~ "needs a :create action"
    end

    test "rejects unknown relationships" do
      routes = ~s(base_route "/items", Item do related :nope, :read end)
      assert errors("BadRelated", routes, ["Item"]) =~ "no relationship with that name"
    end

    test "rejects composite primary keys on routes addressing one record" do
      routes = ~s(base_route "/pairs", Pair do get :read end)
      assert errors("BadKey", routes, ["Pair"]) =~ "composite primary key"
    end

    test "rejects unknown parameter descriptions" do
      routes = ~s|base_route "/items", Item do index :read, parameter_descriptions: [x: "y"] end|
      assert errors("BadParameter", routes, ["Item"]) =~ "unknown parameters: :x"
    end

    test "rejects overlaps between resources and with routes of a resource" do
      across = """
      base_route "/items", Item do
        get :read
      end

      base_route "/items", Pair do
        route :get, "/:other", :read
      end
      """

      assert errors("OverlapAcross", across, ["Item", "Pair"]) =~ "overlaps"

      with_resource = ~s(base_route "/parts", Part do index :read, name: "again" end)
      assert errors("OverlapResource", with_resource, ["Part"]) =~ "overlaps"
    end

    test "names are unique per resource" do
      routes = ~s(base_route "/other", Part do index :read end)
      assert errors("BadName", routes, ["Part"]) =~ ~s(both have the name "spare.index")
    end

    test "rejects resources outside the domain or without the extension" do
      foreign = ~s(base_route "/items", Item do get :read end)
      assert errors("Foreign", foreign, ["Part"]) =~ "not one of its `resources`"

      plain = ~s(base_route "/plain", Plain do get :read end)
      assert errors("NoExtension", plain, ["Plain"]) =~ "does not use the `AshRest` extension"
    end
  end

  test "base_route paths must start with a slash" do
    assert_raise Spark.Error.DslError, ~r/must start with "\/"/, fn ->
      errors("BadBase", ~s(base_route "items", Item do get :read end), ["Item"])
    end
  end

  test "a resource declaring routes needs a base" do
    assert_raise Spark.Error.DslError, ~r/`base` is required/, fn ->
      defmodule Elixir.AshRest.DomainRoutesTest.NoBase do
        use Ash.Resource, domain: nil, data_layer: Ash.DataLayer.Ets, extensions: [AshRest]

        rest do
          routes do
            index :read
          end
        end

        attributes do
          uuid_primary_key :id
        end

        actions do
          defaults [:read]
        end
      end
    end
  end
end
