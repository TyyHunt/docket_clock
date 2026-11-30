require "rails_helper"

RSpec.describe SyncJob, type: :job do
  it "runs one sync per source and mode at a time for 15 minutes and discards an overlapping run" do
    expect(described_class).to have_attributes(concurrency_limit: 1, concurrency_duration: 15.minutes, concurrency_on_conflict: :discard)
    expect(described_class.new("regulations_gov", "window").concurrency_key).to eq("SyncJob/regulations_gov:window")
  end

  it "tries an unavailable provider three times in all, then lets the error surface" do
    allow(Sources).to receive(:sync).and_raise(Sources::Unavailable)

    described_class.perform_later("regulations_gov", "window")
    2.times { perform_enqueued_jobs }

    expect { perform_enqueued_jobs }.to raise_error(Sources::Unavailable)
    expect(Sources).to have_received(:sync).with("regulations_gov", "window").exactly(3).times
  end
end
