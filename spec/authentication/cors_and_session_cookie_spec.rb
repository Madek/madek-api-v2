require "spec_helper"

describe "CORS and session cookie" do
  let(:csrf_token) { "ab63c8ab-a224-441d-9251-8068f6245252" }
  let(:foreign_origin) { "https://evil.example.com" }
  let(:user) { FactoryBot.create :user, password: "TOPSECRET" }

  def client(headers = {})
    Faraday.new(url: api_base_url, headers: {accept: "application/json"}.merge(headers)) do |conn|
      conn.response :json, content_type: /\bjson$/
      conn.adapter Faraday.default_adapter
    end
  end

  def session_client(user)
    user_session = UserSession.create!(user: user, auth_system: AuthSystem.first.presence,
      token_hash: "hashimotio", created_at: Time.now)
    client(
      Cookie: "#{Madek::Constants::MADEK_SESSION_COOKIE_NAME}=#{user_session.token}; " \
              "madek-anti-csrf-token=#{csrf_token}",
      "x-csrf-token": csrf_token
    )
  end

  describe "CORS" do
    it "does not allow a foreign origin" do
      response = session_client(user).get("/api-v2/auth-info/") { |req| req.headers["Origin"] = foreign_origin }
      expect(response.headers["access-control-allow-origin"]).to be_nil
      expect(response.headers["access-control-allow-credentials"]).to be_nil
    end

    it "does not allow a preflight from a foreign origin" do
      response = client.run_request(:options, "/api-v2/auth-info/", nil,
        "Origin" => foreign_origin, "Access-Control-Request-Method" => "GET")
      expect(response.headers["access-control-allow-origin"]).to be_nil
      expect(response.headers["access-control-allow-credentials"]).to be_nil
    end
  end

  # Session cookie Secure / SameSite flags are set by the auth service
  # (password sign-in was removed from api-v2).

  describe "sign-out" do
    it "is not possible via GET" do
      expect(session_client(user).get("/api-v2/sign-out/").status).to be_in [404, 405]
    end

    it "works via POST" do
      expect(session_client(user).post("/api-v2/sign-out/").status).to eq 200
    end
  end
end
