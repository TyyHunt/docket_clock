require "net/http"
require "json"
require "fileutils"

class Consumer
  POLL_SECONDS = 5
  MAX_BACKOFF = 60

  def self.get(uri, token)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 10) do |connection|
      response = connection.request(Net::HTTP::Get.new(uri, "Authorization" => "Bearer #{token}", "Accept" => "application/json"))
      [ response.code.to_i, response.each_header.to_h, response.body ]
    end
  end

  def initialize(base_url:, token:, state_path:, http: Consumer.method(:get), sleep: Kernel.method(:sleep), out: $stdout, rename: File.method(:rename), limit: 100)
    @base_url = base_url
    @token = token
    @state_path = state_path
    @http = http
    @sleep = sleep
    @out = out
    @rename = rename
    @limit = limit
  end

  def run(once: false, from: nil)
    state = File.exist?(@state_path) ? JSON.parse(File.read(@state_path)) : { "cursor" => 0, "dockets" => {} }
    state["cursor"] = from if from
    failures = 0

    loop do
      status, headers, body = request(state["cursor"])
      case status
      when 200
        failures = 0
        page = JSON.parse(body)
        page["events"].each { |event| apply(state, event) }
        state["cursor"] = page["next_after"]
        save(state)
        next if page["events"].any?
        return if once

        @sleep.call(POLL_SECONDS)
      when 429
        @sleep.call(Integer(headers.fetch("retry-after", MAX_BACKOFF)))
      when 400..499
        raise "The server answered #{status}; check DOCKET_CLOCK_TOKEN and DOCKET_CLOCK_URL."
      else
        @sleep.call([ 2**failures, MAX_BACKOFF ].min)
        failures += 1
      end
    end
  end

  private

  def request(cursor)
    @http.call(URI("#{@base_url}/api/v1/events?after=#{cursor}&limit=#{@limit}"), @token)
  rescue SystemCallError, IOError, SocketError, Timeout::Error
    [ nil, {}, nil ]
  end

  def apply(state, event)
    docket = event.fetch("docket")
    return if state["dockets"].dig(docket["key"], "event_id").to_i >= event["id"]

    state["dockets"][docket["key"]] = docket.merge("event_id" => event["id"])
    @out.puts [ event["id"], event["kind"], docket["key"], docket["status"], docket["plan_closes_at"] ].join(" ")
  end

  def save(state)
    temporary = "#{@state_path}.tmp"
    FileUtils.mkdir_p(File.dirname(@state_path))
    File.open(temporary, "w") do |file|
      file.write(JSON.pretty_generate(state) + "\n")
      file.fsync
    end
    @rename.call(temporary, @state_path)
  end
end
