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
    expect(Sources).to have_received(:sync).with("regulations_gov", "window", targets: nil).exactly(3).times
  end

  it "queues a sweep of the dockets a complete Regulations.gov window missed" do
    allow(Sources).to receive(:sync).and_return([ "CMS-2026-3533" ])

    expect { described_class.perform_now("regulations_gov", "window") }.to have_enqueued_job(described_class).with("regulations_gov", "sweep", [ "CMS-2026-3533" ])
  end

  it "queues nothing when no docket needs a sweep" do
    allow(Sources).to receive(:sync).and_return([])

    expect { described_class.perform_now("regulations_gov", "window") }.not_to have_enqueued_job
  end

  it "passes a sweep's dockets to the sync, and keys its concurrency by source and mode alone" do
    allow(Sources).to receive(:sync).and_return([])

    described_class.perform_now("regulations_gov", "sweep", [ "CMS-2026-3533" ])

    expect(Sources).to have_received(:sync).with("regulations_gov", "sweep", targets: [ "CMS-2026-3533" ])
    expect(described_class.new("regulations_gov", "sweep", [ "CMS-2026-3533" ]).concurrency_key).to eq("SyncJob/regulations_gov:sweep")
  end
end
