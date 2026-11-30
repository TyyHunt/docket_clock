module Sources
  Malformed = Class.new(StandardError)
  Unavailable = Class.new(StandardError)
  PARSE_ERRORS = [ JSON::ParserError, KeyError, TypeError, NoMethodError, ArgumentError ].freeze
  STALE_AFTER = 3.hours

  def self.sync(source, mode, transport: Transport::Live.new(api_key: ENV["REGULATIONS_GOV_API_KEY"]))
    Sync.new(source, mode, transport: transport).call
  end

  def self.last_good_reads
    good = Fetch.where.not(applied_at: nil).or(Fetch.where(status: "unchanged"))
    %w[federal_register regulations_gov].index_with(nil).merge(good.group(:source).maximum(:fetched_at))
  end
end
