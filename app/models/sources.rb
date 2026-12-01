module Sources
  Malformed = Class.new(StandardError)
  Unavailable = Class.new(StandardError)
  PARSE_ERRORS = [ JSON::ParserError, KeyError, TypeError, NoMethodError, ArgumentError ].freeze
  STALE_AFTER = 3.hours

  def self.sync(source, mode, transport: Transport::Live.new(api_key: ENV["REGULATIONS_GOV_API_KEY"]), targets: nil)
    Sync.new(source, mode, transport: transport, targets: targets).call
  end

  def self.reparse(original)
    fetch = Fetch.create!(
      original.slice(:source, :mode, :request_key, :http_status, :rate_remaining, :body, :body_sha256, :fetched_at).merge(status: "ok", replayed_from_id: original.id)
    )
    Dockets.apply(fetch, Sync::PARSERS.fetch(fetch.source).call(fetch.body))
    fetch
  rescue Malformed
    fetch.update!(status: "malformed")
    fetch
  end

  def self.last_good_reads
    good = Fetch.where.not(applied_at: nil).or(Fetch.where(status: "unchanged"))
    %w[federal_register regulations_gov].index_with(nil).merge(good.group(:source).maximum(:fetched_at))
  end
end
