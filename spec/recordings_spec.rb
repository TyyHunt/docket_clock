require "rails_helper"

RSpec.describe "Provider recordings" do
  let(:recordings) { Rails.root.join("spec/fixtures/files/providers") }
  let(:bodies) { Dir.glob(recordings.join("**", "*.json")).reject { |path| path.end_with?(".meta.json") } }

  def key_findings(dir, key:)
    Dir.glob(File.join(dir, "**", "*")).select { |path| File.file?(path) }.flat_map do |path|
      text = File.binread(path)
      reasons = []
      reasons << "api_key=" if text.match?(/api_key=/i)
      reasons << "X-Api-Key" if text.match?(/"x-api-key"\s*:/i)
      reasons << "the configured key" if key.present? && text.include?(key.b)
      reasons.map { |reason| "#{path}: #{reason}" }
    end
  end

  def planted(text)
    dir = Dir.mktmpdir
    File.write(File.join(dir, "planted.json"), text)
    yield dir
  ensure
    FileUtils.rm_rf(dir)
  end

  it "flags a planted api_key=" do
    planted('{"next":"/v4/documents?api_key=abc"}') do |dir|
      expect(key_findings(dir, key: nil)).to eq([ "#{dir}/planted.json: api_key=" ])
    end
  end

  it "flags a planted X-Api-Key header" do
    planted('{"headers":{"X-Api-Key":"abc"}}') do |dir|
      expect(key_findings(dir, key: nil)).to eq([ "#{dir}/planted.json: X-Api-Key" ])
    end
  end

  it "does not flag a response header that only names X-Api-Key" do
    planted('{"access-control-allow-headers":"X-Api-Key, Content-Type"}') do |dir|
      expect(key_findings(dir, key: nil)).to be_empty
    end
  end

  it "flags the configured key without printing it" do
    planted('{"token":"s3cret-value"}') do |dir|
      expect(key_findings(dir, key: "s3cret-value")).to eq([ "#{dir}/planted.json: the configured key" ])
    end
  end

  it "holds at least one capture" do
    expect(bodies).not_to be_empty
  end

  it "holds no API key" do
    expect(key_findings(recordings, key: ENV["REGULATIONS_GOV_API_KEY"])).to be_empty
  end

  it "gives every recording a sidecar naming its request" do
    bodies.each do |body|
      sidecar = JSON.parse(File.read(body.delete_suffix(".json") + ".meta.json"))
      expect(sidecar).to include("source", "mode", "request_key", "http_status", "headers", "fetched_at")
    end
  end

  it "parses every recorded body with its source's parser" do
    bodies.each do |body|
      source = JSON.parse(File.read(body.delete_suffix(".json") + ".meta.json")).fetch("source")
      expect { Sources::Sync::PARSERS.fetch(source).call(File.read(body)) }.not_to raise_error, body
    end
  end
end
