require "spec_helper"

describe "Custom URL visibility" do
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
  let(:other_user) { FactoryBot.create :user }
  let(:admin_user) do
    user = FactoryBot.create :user
    FactoryBot.create :admin, user: user
    user
  end
  let(:anonymous_client) { json_client }

  let(:public_entry) { FactoryBot.create :media_entry, responsible_user: owner, get_metadata_and_previews: true }
  let(:private_entry) { FactoryBot.create :media_entry, responsible_user: owner, get_metadata_and_previews: false }
  let(:public_collection) { FactoryBot.create :collection, responsible_user: owner, get_metadata_and_previews: true }
  let(:private_collection) { FactoryBot.create :collection, responsible_user: owner, get_metadata_and_previews: false }

  let!(:public_entry_url) do
    FactoryBot.create :custom_url, media_entry: public_entry, creator: owner, updator: owner
  end
  let!(:private_entry_url) do
    FactoryBot.create :custom_url, media_entry: private_entry, creator: owner, updator: owner
  end
  let!(:public_collection_url) do
    FactoryBot.create :custom_url, collection: public_collection, creator: owner, updator: owner
  end
  let!(:private_collection_url) do
    FactoryBot.create :custom_url, collection: private_collection, creator: owner, updator: owner
  end

  def listed_ids(client)
    response = client.get("/api-v2/custom_urls/")
    expect(response.status).to eq 200
    response.body.map { |row| row["id"] }
  end

  describe "index" do
    it "lists custom URLs of public resources to anonymous" do
      ids = listed_ids(anonymous_client)
      expect(ids).to include public_entry_url.id
      expect(ids).to include public_collection_url.id
    end

    it "does not list custom URLs of private resources to anonymous" do
      ids = listed_ids(anonymous_client)
      expect(ids).not_to include private_entry_url.id
      expect(ids).not_to include private_collection_url.id
    end

    it "does not list custom URLs of private resources to another user" do
      ids = listed_ids(session_client(other_user))
      expect(ids).not_to include private_entry_url.id
      expect(ids).not_to include private_collection_url.id
    end

    it "lists custom URLs of private resources to the responsible user" do
      ids = listed_ids(session_client(owner))
      expect(ids).to include private_entry_url.id
      expect(ids).to include private_collection_url.id
    end

    it "does not list custom URLs of private resources to an admin on the user route" do
      ids = listed_ids(session_client(admin_user))
      expect(ids).not_to include private_entry_url.id
      expect(ids).not_to include private_collection_url.id
    end

    it "does not list custom URLs of a soft-deleted public entry" do
      public_entry.update_column(:deleted_at, 1.day.ago)
      expect(listed_ids(anonymous_client)).not_to include public_entry_url.id
      expect(listed_ids(session_client(owner))).not_to include public_entry_url.id
    end
  end

  describe "GET /custom_urls/:id" do
    it "returns a custom URL of a public entry to anonymous" do
      expect(anonymous_client.get("/api-v2/custom_urls/#{public_entry_url.id}").status).to eq 200
    end

    it "does not return a custom URL of a private entry to anonymous" do
      expect(anonymous_client.get("/api-v2/custom_urls/#{private_entry_url.id}").status).to eq 404
    end

    it "does not return a custom URL of a private collection to another user" do
      expect(session_client(other_user).get("/api-v2/custom_urls/#{private_collection_url.id}").status).to eq 404
    end

    it "returns a custom URL of a private collection to the responsible user" do
      expect(session_client(owner).get("/api-v2/custom_urls/#{private_collection_url.id}").status).to eq 200
    end

    it "does not return a custom URL of a private entry to an admin on the user route" do
      expect(session_client(admin_user).get("/api-v2/custom_urls/#{private_entry_url.id}").status).to eq 404
    end

    it "does not return a custom URL of a soft-deleted public collection" do
      public_collection.update_column(:deleted_at, 1.day.ago)
      expect(anonymous_client.get("/api-v2/custom_urls/#{public_collection_url.id}").status).to eq 404
      expect(session_client(owner).get("/api-v2/custom_urls/#{public_collection_url.id}").status).to eq 404
    end
  end
end
