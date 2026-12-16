require "spec_helper"

# Index/GET-by-id do not filter on is_published; visibility follows permissions.
describe "is_published visibility for media-entries" do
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

  let(:anonymous_client) do
    json_client(Cookie: "madek-anti-csrf-token=#{csrf_token}", "x-csrf-token": csrf_token)
  end
  let(:owner_client) { session_client(owner) }
  let(:other_user_client) { session_client(other_user) }
  let(:admin_client) { session_client(admin_user) }

  # Drafts cannot be in collections (DB trigger); index via responsible_user_id.
  let!(:published_public) do
    FactoryBot.create :media_entry, responsible_user: owner,
      is_published: true, get_metadata_and_previews: true
  end
  let!(:unpublished_public) do
    FactoryBot.create :media_entry, responsible_user: owner,
      is_published: false, get_metadata_and_previews: true
  end
  let!(:published_private) do
    FactoryBot.create :media_entry, responsible_user: owner,
      is_published: true, get_metadata_and_previews: false
  end
  let!(:unpublished_private) do
    FactoryBot.create :media_entry, responsible_user: owner,
      is_published: false, get_metadata_and_previews: false
  end

  def listed_ids(client, media_entry_filter: {})
    filter_by = {media_entry: {responsible_user_id: owner.id}.merge(media_entry_filter)}
    response = client.get("/api-v2/media-entries/", "filter_by" => filter_by.to_json)
    expect(response.status).to eq 200
    response.body["media_entries"].map { |e| e["id"] }
  end

  def get_status(client, entry)
    client.get("/api-v2/media-entries/#{entry.id}").status
  end

  describe "index (no is_published filter)" do
    it "lists published and unpublished public entries for anonymous" do
      ids = listed_ids(anonymous_client)
      expect(ids).to include(published_public.id, unpublished_public.id)
      expect(ids).not_to include(published_private.id, unpublished_private.id)
    end

    it "lists published and unpublished public entries for an unrelated user" do
      ids = listed_ids(other_user_client)
      expect(ids).to include(published_public.id, unpublished_public.id)
      expect(ids).not_to include(published_private.id, unpublished_private.id)
    end

    it "lists all of the owner's entries for the responsible user (incl. unpublished private)" do
      ids = listed_ids(owner_client)
      expect(ids).to include(
        published_public.id, unpublished_public.id,
        published_private.id, unpublished_private.id
      )
    end

    it "does not privilege admin on user routes: same as an unrelated user" do
      ids = listed_ids(admin_client)
      expect(ids).to include(published_public.id, unpublished_public.id)
      expect(ids).not_to include(published_private.id, unpublished_private.id)
    end
  end

  describe "index filter_by media_entry.is_published" do
    it "restricts anonymous to published when filter is true" do
      ids = listed_ids(anonymous_client, media_entry_filter: {is_published: true})
      expect(ids).to include(published_public.id)
      expect(ids).not_to include(unpublished_public.id, published_private.id, unpublished_private.id)
    end

    it "restricts anonymous to unpublished when filter is false" do
      ids = listed_ids(anonymous_client, media_entry_filter: {is_published: false})
      expect(ids).to include(unpublished_public.id)
      expect(ids).not_to include(published_public.id, published_private.id, unpublished_private.id)
    end

    it "lets the owner filter unpublished including private ones" do
      ids = listed_ids(owner_client, media_entry_filter: {is_published: false})
      expect(ids).to include(unpublished_public.id, unpublished_private.id)
      expect(ids).not_to include(published_public.id, published_private.id)
    end
  end

  describe "GET by id" do
    {
      anonymous: {public: 200, private: 401},
      unrelated_user: {public: 200, private: 403},
      owner: {public: 200, private: 200},
      admin: {public: 200, private: 403}
    }.each do |role, expected|
      it "#{role}: public → #{expected[:public]}, private → #{expected[:private]}" do
        client = {
          anonymous: anonymous_client,
          unrelated_user: other_user_client,
          owner: owner_client,
          admin: admin_client
        }.fetch(role)

        expect(get_status(client, published_public)).to eq expected[:public]
        expect(get_status(client, published_private)).to eq expected[:private]
      end
    end

    it "allows anonymous to read unpublished public entries" do
      expect(get_status(anonymous_client, unpublished_public)).to eq 200
      expect(get_status(anonymous_client, published_public)).to eq 200
    end

    it "denies anonymous for private entries regardless of is_published" do
      expect(get_status(anonymous_client, published_private)).to eq 401
      expect(get_status(anonymous_client, unpublished_private)).to eq 401
    end

    it "allows the responsible user to read unpublished private entries" do
      expect(get_status(owner_client, unpublished_private)).to eq 200
    end

    it "denies an unrelated user and admin (user routes) for unpublished private entries" do
      expect(get_status(other_user_client, unpublished_private)).to eq 403
      expect(get_status(admin_client, unpublished_private)).to eq 403
    end
  end
end

describe "collections have no is_published flag" do
  it "does not define is_published on Collection" do
    expect(Collection.column_names).not_to include("is_published")
  end
end
