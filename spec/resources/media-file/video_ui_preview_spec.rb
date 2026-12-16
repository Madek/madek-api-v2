require "spec_helper"

describe "Video media-file UI preview lookup" do
  # Regression: detect-ui-preview-id filters by media_type on a join of
  # previews + media_files (both have media_type). Unqualified media_type
  # caused Postgres "column reference media_type is ambiguous" → 500 for videos.

  let(:media_entry) do
    FactoryBot.create(:media_entry_with_video_media_file,
      get_metadata_and_previews: true,
      get_full_size: true)
  end

  let(:media_file) { media_entry.media_file }

  before do
    3.times do
      FactoryBot.create(:preview,
        media_file: media_file,
        media_type: "image",
        content_type: "image/jpeg",
        thumbnail: "large")
    end
    FactoryBot.create(:preview,
      media_file: media_file,
      media_type: "image",
      content_type: "image/jpeg",
      thumbnail: "medium")
    FactoryBot.create(:preview,
      media_file: media_file,
      media_type: "video",
      content_type: "video/mp4",
      thumbnail: "large")
  end

  describe "GET /api-v2/media-entries/:id/media-files/" do
    let(:response) do
      plain_faraday_json_client.get("/api-v2/media-entries/#{media_entry.id}/media-files/")
    end

    it "returns 200 (no ambiguous media_type)" do
      expect(response.status).to eq 200
    end

    it "returns the video media_type" do
      expect(response.body["media_type"]).to eq "video"
    end

    it "marks exactly one large image preview as used_as_ui_preview" do
      previews = response.body["previews"]
      marked = previews.select { |p| p["used_as_ui_preview"] == true }

      expect(marked.size).to eq 1
      expect(marked.first["thumbnail"]).to eq "large"

      marked_id = marked.first["id"]
      marked_preview = media_file.previews.find(marked_id)
      expect(marked_preview.media_type).to eq "image"
      expect(marked_preview.thumbnail).to eq "large"
    end
  end

  describe "GET /api-v2/media-files/:id" do
    let(:response) do
      plain_faraday_json_client.get("/api-v2/media-files/#{media_file.id}")
    end

    it "returns 200 (no ambiguous media_type)" do
      expect(response.status).to eq 200
    end
  end

  describe "GET /api-v2/media-entries/:id/previews/" do
    let(:response) do
      plain_faraday_json_client.get("/api-v2/media-entries/#{media_entry.id}/previews/")
    end

    it "returns 200 (no ambiguous media_type)" do
      expect(response.status).to eq 200
    end

    it "returns all previews" do
      expect(response.body.map { |p| p["id"] }.sort)
        .to eq media_file.previews.map { |p| p.id.to_s }.sort
    end
  end
end
