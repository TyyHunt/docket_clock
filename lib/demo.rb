class Demo
  CAPTURE = /\A\d{4}-\d{2}-\d{2}T\d{6}Z\z/
  ROOT = Rails.root.join("spec/fixtures/files/providers")

  def self.allowed?(env, database)
    env == "development" && database.end_with?("_development")
  end

  def initialize(root: ROOT, out: $stdout)
    @root = Pathname(root)
    @out = out
  end

  def reset(state_path)
    ActiveRecord::Base.with_connection do |connection|
      connection.execute("TRUNCATE events, docket_claims, dockets, claims, fetches, settings, api_tokens, sessions, users RESTART IDENTITY")
    end
    FileUtils.rm_f(state_path)
  end

  def replay
    @out.puts "No captures in #{@root}; run bin/record first." if captures.empty?
    captures.each { |name| replay_capture(name) }
  end

  def capture_times
    captures.map { |name| time_of(name) }
  end

  def step(direction)
    now = Dockets::Clock.now
    target = direction == "previous" ? capture_times.reverse.find { |time| time < now } : capture_times.find { |time| time > now }
    return unless target

    Dockets::Setting.upsert({ id: 1, demo_clock: target })
    Dockets.replan
  end

  private

  def captures
    @root.exist? ? @root.children.map { |path| path.basename.to_s }.grep(CAPTURE).sort : []
  end

  def time_of(name)
    Time.strptime(name, "%Y-%m-%dT%H%M%S%z")
  end

  def replay_capture(name)
    Dockets::Setting.upsert({ id: 1, demo_clock: time_of(name) })
    transport = Sources::Transport::Replay.new(@root.join(name))
    %w[federal_register regulations_gov].each do |source|
      Sources.sync(source, "window", transport: transport)
    rescue Sources::Unavailable, Sources::Transport::Replay::UnknownRequest => error
      @out.puts "#{name}: #{error.message}"
    end
    @out.puts "Replayed #{name}"
  end
end
