require "net/http"

module Sources
  module Transport
    class Live
      NETWORK_ERRORS = [
        Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError,
        Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error
      ].freeze

      HOSTS = {
        "federal_register" => "https://www.federalregister.gov",
        "regulations_gov" => "https://api.regulations.gov"
      }.freeze

      def self.net_http(uri, headers)
        raise "Live requests are disabled in test" if Rails.env.test?

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 10, max_retries: 0) do |connection|
          connection.request(Net::HTTP::Get.new(uri, headers))
        end
        [ response.code.to_i, response.each_header.to_h, response.body ]
      end

      def initialize(api_key:, http: Live.method(:net_http))
        @api_key = api_key
        @http = http
      end

      def get(source, request_key)
        headers = source == "regulations_gov" ? { "X-Api-Key" => api_key } : {}
        status, response_headers, body = @http.call(URI.join(HOSTS.fetch(source), request_key), headers)
        Response.new(status: status, headers: response_headers, body: body)
      end

      private

      def api_key
        raise ArgumentError, "REGULATIONS_GOV_API_KEY is missing or is not an api.data.gov key" unless @api_key&.match?(/\A\w+\z/)

        @api_key
      end
    end
  end
end
