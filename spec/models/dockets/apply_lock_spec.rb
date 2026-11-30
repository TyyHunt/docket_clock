require "rails_helper"

RSpec.describe "Dockets::Apply lock", :concurrency do
  self.use_transactional_tests = false

  before { truncate }

  let(:release) { Queue.new }
  let(:threads) { [] }
  let!(:docket) { Dockets::Docket.create!(key: "CMS-2026-3763", status: "no_date", rule: "D1") }

  after do
    release << true
    threads.each(&:join)
  ensure
    truncate
  end

  def truncate
    ActiveRecord::Base.with_connection do |connection|
      raise "Refusing to empty #{connection.current_database}" unless connection.current_database.end_with?("_test")

      connection.execute("TRUNCATE events, docket_claims, dockets, claims, fetches RESTART IDENTITY CASCADE")
    end
  end

  def in_thread(&block)
    threads << Thread.new { ActiveRecord::Base.with_connection(&block) }
    threads.last
  end

  def writer_holding_the_lock
    drawn = Queue.new
    in_thread do |connection|
      connection.transaction do
        connection.execute("SELECT pg_advisory_xact_lock(#{Dockets::APPLY_LOCK_KEY})")
        drawn << Dockets::Event.create!(docket_id: docket.id, kind: "docket.opened", payload: {}, occurred_at: Time.current).id
        release.pop
      end
    end
    drawn.pop(timeout: 5) || raise("The first writer drew no event id within 5 seconds")
  end

  def waiting_for_the_lock?
    ActiveRecord::Base.with_connection do |connection|
      connection.select_value(<<~SQL)
        SELECT EXISTS (
          SELECT 1 FROM pg_locks
          WHERE locktype = 'advisory' AND objid::bigint = #{Dockets::APPLY_LOCK_KEY} AND NOT granted
            AND database = (SELECT oid FROM pg_database WHERE datname = current_database())
        )
      SQL
    end
  end

  def wait_until
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 5
    until yield
      raise "Gave up after 5 seconds" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      Thread.pass
    end
  end

  def last_event_id_drawn
    ActiveRecord::Base.with_connection { |connection| connection.select_value("SELECT last_value FROM events_id_seq") }
  end

  def event_ids_after(id)
    Dockets::Event.where("id > ?", id).order(:id).ids
  end

  def read_until_both_commit
    seen = event_ids_after(0)
    release << true
    threads.each(&:join)
    seen + event_ids_after(seen.max || 0)
  end

  def fetch
    Sources::Fetch.create!(source: "regulations_gov", mode: "window", request_key: "/v4/documents", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.utc(2026, 11, 28, 23))
  end

  def claim_data
    Dockets::ClaimData.new(
      source: "regulations_gov", source_id: "CMS-2026-3533-0002", agency: "CMS", rg_docket_id: "CMS-2026-3533",
      fr_document_number: "2026-21420", title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil,
      starts_at: Time.utc(2026, 10, 16, 4), closes_at: Time.utc(2026, 12, 16, 4, 59, 59), closes_precision: "instant",
      closes_raw: "2026-12-16T04:59:59Z", closes_note: nil, withdrawn: false, provider_modified_at: Time.utc(2026, 11, 20, 12)
    )
  end

  it "makes an apply wait for the writer ahead of it, so a reader sees every event id" do
    first_id = writer_holding_the_lock
    read = fetch
    second = in_thread { Dockets.apply(read, [ claim_data ]) }
    wait_until { waiting_for_the_lock? || !second.alive? }

    expect(last_event_id_drawn).to eq(first_id)

    seen = read_until_both_commit

    expect(seen).to match([ first_id, be > first_id ])
    expect(seen).to eq(Dockets::Event.order(:id).ids)
  end

  it "skips an id when the second writer does not take the lock" do
    first_id = writer_holding_the_lock
    second = in_thread { Dockets::Event.create!(docket_id: docket.id, kind: "docket.opened", payload: {}, occurred_at: Time.current) }
    second.join

    seen = read_until_both_commit

    expect(seen).not_to include(first_id)
    expect(Dockets::Event.ids).to include(first_id)
  end
end
