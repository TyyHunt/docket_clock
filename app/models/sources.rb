module Sources
  Malformed = Class.new(StandardError)
  Unavailable = Class.new(StandardError)
  PARSE_ERRORS = [ JSON::ParserError, KeyError, TypeError, NoMethodError, ArgumentError ].freeze

  def self.sync(source, mode, transport: Transport::Live.new(api_key: ENV["REGULATIONS_GOV_API_KEY"]))
    Sync.new(source, mode, transport: transport).call
  end
end
