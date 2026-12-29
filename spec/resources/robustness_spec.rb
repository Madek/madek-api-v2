require "spec_helper"

describe "Robustness of selected routes" do
  let(:csrf_token) { "ab63c8ab-a224-441d-9251-8068f6245252" }

  def json_client(headers = {})
    Faraday.new(url: api_base_url,
      headers: {accept: "application/json", "Content-Type": "application/json"}.merge(headers)) do |conn|
      conn.response :json, content_type: /\bjson$/
      conn.adapter Faraday.default_adapter
    end
  end

  def session_client(user)
    user_session = UserSession.create!(user: user, auth_system: AuthSystem.first.presence,
      token_hash: "hashimotio", created_at: Time.now)
    json_client(
      Cookie: "#{Madek::Constants::MADEK_SESSION_COOKIE_NAME}=#{user_session.token}; " \
              "madek-anti-csrf-token=#{csrf_token}",
      "x-csrf-token": csrf_token
    )
  end

  let(:owner) { FactoryBot.create :user }
  let(:owner_client) { session_client(owner) }

  describe "PUT /api-v2/admin/collections/:collection_id" do
    let(:collection) { FactoryBot.create :collection, responsible_user: owner, layout: "grid" }
    let(:url) { "/api-v2/admin/collections/#{collection.id}" }
    let(:admin_client) { session_client(FactoryBot.create(:admin).user) }

    it "updates the collection for an admin" do
      response = admin_client.put(url, {layout: "list"}.to_json)
      expect(response.status).to eq 200
      expect(collection.reload.layout).to eq "list"
    end

    it "responds 404 for an unknown collection" do
      response = admin_client.put("/api-v2/admin/collections/#{SecureRandom.uuid}", {layout: "list"}.to_json)
      expect(response.status).to eq 404
    end

    it "is forbidden for a non-admin owner" do
      expect(owner_client.put(url, {layout: "list"}.to_json).status).to eq 403
      expect(collection.reload.layout).to eq "grid"
    end
  end

  # The three fields of a set that take a value of a fixed list each. The
  # creation checks them against the lists, and so does the update: what is
  # not in the list is answered with 422 and the set stays as it is.
  describe "PUT /api-v2/collections/:collection_id with layout, sorting and default_resource_type" do
    let(:collection) do
      FactoryBot.create :collection, responsible_user: owner,
        layout: "grid", sorting: "created_at DESC", default_resource_type: "all"
    end
    let(:url) { "/api-v2/collections/#{collection.id}" }
    let(:admin_url) { "/api-v2/admin/collections/#{collection.id}" }
    let(:admin_client) { session_client(FactoryBot.create(:admin).user) }

    def fields
      collection.reload.attributes.slice("layout", "sorting", "default_resource_type")
    end

    it "takes values of the lists" do
      response = owner_client.put(url,
        {layout: "list", sorting: "title ASC", default_resource_type: "entries"}.to_json)
      expect(response.status).to eq 200
      expect(fields).to eq("layout" => "list", "sorting" => "title ASC", "default_resource_type" => "entries")
    end

    it "takes each value of the lists" do
      {"layout" => %w[grid list miniature tiles],
       "sorting" => ["created_at ASC", "created_at DESC", "title ASC", "title DESC",
         "last_change ASC", "last_change DESC", "manual ASC", "manual DESC"],
       "default_resource_type" => %w[collections entries all]}.each do |field, values|
        values.each do |value|
          expect(owner_client.put(url, {field => value}.to_json).status).to eq 200
          expect(fields[field]).to eq value
        end
      end
    end

    %w[layout sorting default_resource_type].each do |field|
      {"a text that is not in the list" => "no such value",
       "a number" => 1,
       "true" => true,
       "an object" => {"a" => "b"},
       "a list with a value of the list" => ["grid", "created_at DESC", "all"],
       "a list of objects" => [{"a" => "b"}]}.each do |name, value|
        it "answers 422 for #{name} as #{field}" do
          before = fields
          expect(owner_client.put(url, {field => value}.to_json).status).to eq 422
          expect(admin_client.put(admin_url, {field => value}.to_json).status).to eq 422
          expect(fields).to eq before
        end
      end
    end
  end

  describe "GET /api-v2/media-entries/ with filter_by.media_entry" do
    let!(:media_entry) do
      FactoryBot.create :media_entry, responsible_user: owner, creator: owner,
        get_metadata_and_previews: true, is_published: true
    end
    let!(:other_media_entry) do
      FactoryBot.create :media_entry, get_metadata_and_previews: true, is_published: true
    end

    def listed_ids(filter)
      response = owner_client.get("/api-v2/media-entries/", filter_by: {media_entry: filter}.to_json)
      expect(response.status).to eq 200
      response.body["media_entries"].map { |me| me["id"] }
    end

    %w[responsible_user_id creator_id].each do |key|
      it "filters by #{key}" do
        ids = listed_ids(key => owner.id)
        expect(ids).to include media_entry.id
        expect(ids).not_to include other_media_entry.id
      end

      it "responds 422 for an invalid #{key}" do
        response = owner_client.get("/api-v2/media-entries/",
          filter_by: {media_entry: {key => "not-a-uuid"}}.to_json)
        expect(response.status).to eq 422
      end
    end
  end

  # filter_by is JSON. Its values end up in SQL expressions, so they have to
  # be plain values: a map there must be rejected, not passed on.
  describe "GET /api-v2/media-entries/ with a structure in a value of filter_by" do
    let(:structure) { {"a" => "b"} }

    def status_for(filter)
      owner_client.get("/api-v2/media-entries/", filter_by: filter.to_json).status
    end

    it "responds 422 for the value of a media_files filter" do
      expect(status_for(media_files: [{key: "content_type", value: structure}])).to eq 422
    end

    it "responds 422 for the value of a meta_data filter" do
      expect(status_for(meta_data: [{key: "madek_core:title", value: structure}])).to eq 422
    end

    it "responds 422 for the key of a meta_data filter" do
      expect(status_for(meta_data: [{key: structure}])).to eq 422
    end

    it "responds 422 for the value of a permissions filter" do
      expect(status_for(permissions: [{key: "responsible_user", value: structure}])).to eq 422
    end

    it "responds 422 for a property of media_entry" do
      expect(status_for(media_entry: {creator_id: structure})).to eq 422
    end

    it "responds 422 for search" do
      expect(status_for(search: structure)).to eq 422
    end

    it "responds 422 when filter_by is not a map" do
      expect(status_for([structure])).to eq 422
      expect(status_for("text")).to eq 422
    end

    it "responds 200 for a filter with plain values" do
      expect(status_for(media_entry: {is_published: true, creator_id: owner.id},
        media_files: [{key: "content_type", value: "image/jpeg"}],
        meta_data: [{key: "madek_core:title", match: "nothing with this title"}],
        search: "nothing like this")).to eq 200
    end
  end
end
