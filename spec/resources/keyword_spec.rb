require "spec_helper"
require "shared/audit-validator"

context "Getting a keyword resource without authentication" do
  before :each do
    @keyword = FactoryBot.create(:keyword, external_uris: ["http://example.com"])
  end

  let :plain_json_response do
    plain_faraday_json_client.get("/api-v2/keywords/#{@keyword.id}")
  end

  it "responds with 200" do
    expect(plain_json_response.status).to be == 200
    expect(plain_json_response.body).to be_a(Hash)
  end

  it "has the proper data" do
    keyword = plain_json_response.body
    expect(
      keyword.except("created_at", "updated_at")
    ).to eq(
      @keyword.attributes.with_indifferent_access
              .except(:creator_id, :created_at, :updated_at)
              .merge(external_uri: keyword["external_uris"].first)
    )
  end
end

context "Getting keywords by pagination" do
  before :each do
    @keywords = []
    10.times do
      @keywords << FactoryBot.create(:keyword, external_uris: ["http://example.com"])
    end
  end

  it "responses with 200" do
    resp1 = plain_faraday_json_client.get("/api-v2/keywords/?page=1&size=5")
    expect(resp1.status).to be == 200
    expect(resp1.body["data"].count).to be 5

    resp2 = plain_faraday_json_client.get("/api-v2/keywords/?page=2&size=5")
    expect(resp2.status).to be == 200
    expect(resp2.body["data"].count).to be 5
    expect(resp2.body["pagination"].count).to be

    expect(lists_of_maps_different?(resp1.body["data"], resp2.body["data"])).to eq true
  end

  it "responses with 404 without trailing /" do
    resp = plain_faraday_json_client.get("/api-v2/keywords")
    expect(resp.status).to be == 404
  end

  it "responses with 200" do
    resp = plain_faraday_json_client.get("/api-v2/keywords/")
    expect(resp.status).to be == 200
    expect(resp.body["keywords"].count).to be 10
  end

  it "responses with 200" do
    resp = plain_faraday_json_client.get("/api-v2/keywords/")
    expect(resp.status).to be == 200
    expect(resp.body["keywords"].count).to be 10
  end
end

context "Keyword vocabulary visibility" do
  let(:hidden_vocab) { FactoryBot.create(:vocabulary, enabled_for_public_view: false) }
  let(:hidden_meta_key) do
    FactoryBot.create(:meta_key_keywords,
      id: "#{hidden_vocab.id}:keywords",
      vocabulary: hidden_vocab)
  end
  let(:hidden_keyword) do
    FactoryBot.create(:keyword, meta_key: hidden_meta_key, external_uris: ["http://example.com"])
  end

  it "does not return a keyword of a hidden vocabulary to anonymous" do
    expect(plain_faraday_json_client.get("/api-v2/keywords/#{hidden_keyword.id}").status).to be == 404
  end

  it "does not list a keyword of a hidden vocabulary to anonymous" do
    resp = plain_faraday_json_client.get("/api-v2/keywords/")
    expect(resp.status).to be == 200
    expect(resp.body["keywords"].map { |k| k["id"] }).not_to include hidden_keyword.id
  end

  context "signed-in user" do
    include_context :json_client_for_authenticated_token_user do
      it "returns a hidden-vocabulary keyword with view permission" do
        Permissions::VocabularyUserPermission.create!(user_id: user.id,
          view: true,
          vocabulary: hidden_vocab)
        expect(client.get("/api-v2/keywords/#{hidden_keyword.id}").status).to be == 200
        resp = client.get("/api-v2/keywords/")
        expect(resp.body["keywords"].map { |k| k["id"] }).to include hidden_keyword.id
      end

      it "does not return a hidden-vocabulary keyword without view permission" do
        expect(client.get("/api-v2/keywords/#{hidden_keyword.id}").status).to be == 404
      end

      it "returns a hidden-vocabulary keyword with group view permission" do
        group = FactoryBot.create :group
        group.users << user
        Permissions::VocabularyGroupPermission.create!(group_id: group.id,
          view: true,
          vocabulary: hidden_vocab)
        expect(client.get("/api-v2/keywords/#{hidden_keyword.id}").status).to be == 200
        resp = client.get("/api-v2/keywords/")
        expect(resp.body["keywords"].map { |k| k["id"] }).to include hidden_keyword.id
      end
    end
  end

  context "admin on the user keyword route" do
    include_context :json_client_for_authenticated_token_admin do
      it "does not return a hidden-vocabulary keyword without view permission" do
        expect(client.get("/api-v2/keywords/#{hidden_keyword.id}").status).to be == 404
        resp = client.get("/api-v2/keywords/")
        expect(resp.body["keywords"].map { |k| k["id"] }).not_to include hidden_keyword.id
      end

      it "still returns the keyword on the admin route" do
        expect(client.get("/api-v2/admin/keywords/#{hidden_keyword.id}").status).to be == 200
      end
    end
  end
end
