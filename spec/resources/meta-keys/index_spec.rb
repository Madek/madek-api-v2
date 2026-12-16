require "spec_helper"

describe "index" do
  include_context :json_client_for_authenticated_token_user do
    let :meta_keys_resource do
      client.get("/api-v2/meta-keys/")
    end

    context "when meta key has io mappings" do
      it "returns the same io_mappings shape on list as on get-by-id" do
        vocabulary = FactoryBot.create(:vocabulary, enabled_for_public_view: true)
        meta_key = FactoryBot.create(:meta_key,
          id: "#{vocabulary.id}:#{Faker::Lorem.word}",
          vocabulary: vocabulary)
        io_interface_1 = FactoryBot.create(:io_interface)
        io_interface_2 = FactoryBot.create(:io_interface)
        io_mapping_1 = FactoryBot.create(:io_mapping, io_interface: io_interface_1, meta_key: meta_key)
        io_mapping_2 = FactoryBot.create(:io_mapping, io_interface: io_interface_1, meta_key: meta_key)
        io_mapping_3 = FactoryBot.create(:io_mapping, io_interface: io_interface_2, meta_key: meta_key)

        get_body = client.get("/api-v2/meta-keys/#{meta_key.id}").body
        list_item = meta_keys_resource.body["meta-keys"].find { |mk| mk["id"] == meta_key.id }

        expect(list_item["io_mappings"]).to contain_exactly(
          a_hash_including("id" => io_interface_1.id,
            "keys" => contain_exactly(
              {"key" => io_mapping_1.key_map},
              {"key" => io_mapping_2.key_map}
            )),
          a_hash_including("id" => io_interface_2.id,
            "keys" => contain_exactly(
              {"key" => io_mapping_3.key_map}
            ))
        )
        expect(list_item["io_mappings"]).to eq get_body["io_mappings"]
      end
    end

    it "should return 200 with only viewable by public meta-keys" do
      vocab = FactoryBot.create(:vocabulary, enabled_for_public_view: false)
      meta_key = FactoryBot.create(:meta_key,
        id: "#{vocab.id}:#{Faker::Lorem.word}",
        vocabulary: vocab)
      expect(meta_keys_resource.status).to be == 200

      meta_keys_resource.body["meta-keys"].each do |mk|
        expect(mk["id"]).not_to be == meta_key.id
      end
    end

    context "when user is authenticated" do
      context "when view permission is true" do
        it "returns meta key in collection through the user permissions" do
          vocabulary = FactoryBot.create(:vocabulary,
            enabled_for_public_view: false)
          meta_key = FactoryBot.create(:meta_key,
            id: "#{vocabulary.id}:#{Faker::Lorem.word}",
            vocabulary: vocabulary)
          Permissions::VocabularyUserPermission.create!(user_id: user.id,
            view: true,
            vocabulary: vocabulary)
          data = meta_keys_resource.body["meta-keys"].map { |mk| mk["id"] }
          expect(data).to include meta_key.id
          # expect(data).to have_key 'id'
          # expect(data['id']).to eq meta_key.id
        end

        it "returns meta key in collection through the group permissions" do
          vocabulary = FactoryBot.create(:vocabulary,
            enabled_for_public_view: false)
          meta_key = FactoryBot.create(:meta_key,
            id: "#{vocabulary.id}:#{Faker::Lorem.word}",
            vocabulary: vocabulary)
          group = FactoryBot.create :group
          group.users << user
          Permissions::VocabularyGroupPermission.create!(group_id: group.id,
            view: true,
            vocabulary: vocabulary)

          data = meta_keys_resource.body["meta-keys"].map { |mk| mk["id"] }
          expect(data).to include meta_key.id
        end
      end

      context "when view permission is false" do
        it "does not return meta key through the user permissions" do
          vocabulary = FactoryBot.create(:vocabulary,
            enabled_for_public_view: false)
          meta_key = FactoryBot.create(:meta_key,
            id: "#{vocabulary.id}:#{Faker::Lorem.word}",
            vocabulary: vocabulary)
          Permissions::VocabularyUserPermission.create!(user_id: user.id,
            view: false,
            vocabulary: vocabulary)

          data = meta_keys_resource.body["meta-keys"].map { |mk| mk["id"] }
          expect(data).not_to include meta_key.id
        end

        it "does not return meta key through the group permissions" do
          vocabulary = FactoryBot.create(:vocabulary,
            enabled_for_public_view: false)
          meta_key = FactoryBot.create(:meta_key,
            id: "#{vocabulary.id}:#{Faker::Lorem.word}",
            vocabulary: vocabulary)
          group = FactoryBot.create :group
          group.users << user
          vgp = Permissions::VocabularyGroupPermission.create!(group_id: group.id,
            view: false,
            vocabulary: vocabulary)
          expect(vgp).not_to be nil

          data = meta_keys_resource.body["meta-keys"].map { |mk| mk["id"] }
          expect(data).not_to include meta_key.id
        end
      end
    end
  end
end
