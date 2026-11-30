class Demo
  CAPTURE = /\A\d{4}-\d{2}-\d{2}T\d{6}Z\z/

  def self.allowed?(env, database)
    env == "development" && database.end_with?("_development")
  end

  def initialize(root: Rails.root.join("spec/fixtures/files/providers"), out: $stdout)
    @root = Pathname(root)
    @out = out
  end

  def replay
    captures = @root.exist? ? @root.children.map { |path| path.basename.to_s }.grep(CAPTURE).sort : []
    @out.puts "No captures in #{@root}; run bin/record first." if captures.empty?
    captures.each { |name| replay_capture(name) }
  end

  private

  def replay_capture(name)
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.strptime(name, "%Y-%m-%dT%H%M%S%z") })
    transport = Sources::Transport::Replay.new(@root.join(name))
    %w[federal_register regulations_gov].each do |source|
      Sources.sync(source, "window", transport: transport)
    rescue Sources::Unavailable => error
      @out.puts "#{name}: #{error.message}"
    end
    @out.puts "Replayed #{name}"
  end
end
