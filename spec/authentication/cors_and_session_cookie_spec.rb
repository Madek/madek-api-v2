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

    context "with a configured allowed origin" do
      let(:allowed_origin) { "https://allowed.example.com" }
      let(:config_local_path) { "config/settings.local.yml" }

      def allowed_origin_accepted?
        client.run_request(:options, "/api-v2/auth-info/", nil,
          "Origin" => allowed_origin, "Access-Control-Request-Method" => "GET")
          .headers["access-control-allow-origin"] == allowed_origin
      end

      # the api reloads its config files every second
      def wait_for_config_reload(timeout: 10)
        deadline = Time.now + timeout
        until yield
          raise "config reload not picked up within #{timeout}s" if Time.now > deadline
          sleep 0.2
        end
      end

      before :each do
        @original_config_local = File.exist?(config_local_path) ? File.read(config_local_path) : nil
        config_local = (@original_config_local && YAML.safe_load(@original_config_local)) || {}
        File.write(config_local_path,
          config_local.merge("madek_api_cors_allowed_origins" => [allowed_origin]).to_yaml)
        wait_for_config_reload { allowed_origin_accepted? }
      end

      after :each do
        # deep-merge keeps removed keys, so clear the allow-list explicitly first
        config_local = (@original_config_local && YAML.safe_load(@original_config_local)) || {}
        File.write(config_local_path,
          {"madek_api_cors_allowed_origins" => []}.merge(config_local).to_yaml)
        wait_for_config_reload { !allowed_origin_accepted? }
        if @original_config_local
          File.write(config_local_path, @original_config_local)
        else
          File.delete(config_local_path)
        end
      end

      it "allows a credentialed request from the allowed origin" do
        response = session_client(user).get("/api-v2/auth-info/") { |req|
          req.headers["Origin"] = allowed_origin
        }
        expect(response.headers["access-control-allow-origin"]).to eq allowed_origin
        expect(response.headers["access-control-allow-credentials"]).to eq "true"
      end

      it "allows a preflight from the allowed origin" do
        response = client.run_request(:options, "/api-v2/auth-info/", nil,
          "Origin" => allowed_origin, "Access-Control-Request-Method" => "GET")
        expect(response.headers["access-control-allow-origin"]).to eq allowed_origin
        expect(response.headers["access-control-allow-credentials"]).to eq "true"
      end

      it "allows a POST sign-out preflight requesting X-CSRF-Token" do
        response = client.run_request(:options, "/api-v2/sign-out/", nil,
          "Origin" => allowed_origin,
          "Access-Control-Request-Method" => "POST",
          "Access-Control-Request-Headers" => "x-csrf-token")
        expect(response.headers["access-control-allow-origin"]).to eq allowed_origin
        expect(response.headers["access-control-allow-credentials"]).to eq "true"
        allowed_headers = response.headers["access-control-allow-headers"].to_s.downcase
        expect(allowed_headers).to include("x-csrf-token")
      end

      it "allows a PATCH preflight from the allowed origin" do
        response = client.run_request(:options, "/api-v2/admin/people/#{user.person_id}", nil,
          "Origin" => allowed_origin,
          "Access-Control-Request-Method" => "PATCH",
          "Access-Control-Request-Headers" => "content-type, x-csrf-token")
        expect(response.headers["access-control-allow-origin"]).to eq allowed_origin
        expect(response.headers["access-control-allow-methods"].to_s.upcase).to include("PATCH")
      end

      it "still rejects a foreign origin while an allow-list is configured" do
        response = session_client(user).get("/api-v2/auth-info/") { |req|
          req.headers["Origin"] = foreign_origin
        }
        expect(response.headers["access-control-allow-origin"]).to be_nil
        expect(response.headers["access-control-allow-credentials"]).to be_nil
      end
    end
  end

  describe "sign-out" do
    it "is not possible via GET" do
      expect(session_client(user).get("/api-v2/sign-out/").status).to be_in [404, 405]
    end

    it "works via POST" do
      expect(session_client(user).post("/api-v2/sign-out/").status).to eq 200
    end
  end
end
