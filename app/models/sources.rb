module Sources
  Malformed = Class.new(StandardError)
  Unavailable = Class.new(StandardError)

  def self.sync(source, transport:)
    Sync.new(source, transport: transport).call
  end
end
