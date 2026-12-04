require "rails_helper"

RSpec.describe "Context boundary" do
  def violations(root)
    Dir.glob(File.join(root, "{app,lib}", "**", "*.{rb,rake,erb}")).sort.flat_map do |path|
      file = path.delete_prefix("#{root}/")
      text = File.read(path)
      found = []

      unless file.start_with?("app/models/sources")
        found << "#{file}: Net::HTTP" if text.include?("Net::HTTP")
        found << "#{file}: JSON.parse" if text.include?("JSON.parse")
        found << "#{file}: Sources" if file.start_with?("app/models/") && text.match?(/\bSources(::|\.)/)
      end

      found << "#{file}: clock" if file != "app/models/dockets/clock.rb" && text.match?(/\b(Time\.(now|current)|Date\.today)\b/)
      found << "#{file}: end_of_day" if text.include?("end_of_day")
      found << "#{file}: ::date" if file != "app/models/dockets/docket.rb" && text.include?("::date")

      unless file == "app/models/dockets/apply.rb"
        found << "#{file}: pg_advisory" if text.include?("pg_advisory")
        found << "#{file}: event write" if text.match?(/\bEvent\.(create|insert|upsert)|INSERT INTO events/i)
      end

      found
    end
  end

  it "finds each kind of planted violation" do
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "app/models/dockets"))
      File.write(File.join(root, "app/models/dockets/claim.rb"), "Net::HTTP.get(uri)\nJSON.parse(body)\nSources.last_good_reads\nTime.current.end_of_day\n")
      File.write(File.join(root, "app/models/dockets/docket.rb"), "connection.execute('SELECT pg_advisory_xact_lock(1)')\nEvent.create!(kind: 'docket.opened')\n")
      FileUtils.mkdir_p(File.join(root, "app/jobs"))
      File.write(File.join(root, "app/jobs/sync_job.rb"), "retry_on Sources::Unavailable\nNet::HTTP.get(uri)\nwhere('fetched_at::date = ?', day)\n")

      expect(violations(root)).to eq([
        "app/jobs/sync_job.rb: Net::HTTP",
        "app/jobs/sync_job.rb: ::date",
        "app/models/dockets/claim.rb: Net::HTTP",
        "app/models/dockets/claim.rb: JSON.parse",
        "app/models/dockets/claim.rb: Sources",
        "app/models/dockets/claim.rb: clock",
        "app/models/dockets/claim.rb: end_of_day",
        "app/models/dockets/docket.rb: pg_advisory",
        "app/models/dockets/docket.rb: event write"
      ])
    end
  end

  it "holds in this application" do
    expect(violations(Rails.root.to_s)).to be_empty
  end
end
