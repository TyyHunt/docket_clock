module Sources
  module Transport
    class Replay
      UnknownRequest = Class.new(StandardError)

      def initialize(dir)
        @recordings = Dir.glob(File.join(dir, "**", "*.meta.json")).to_h do |sidecar_path|
          sidecar = JSON.parse(File.read(sidecar_path))
          [ [ sidecar.fetch("source"), sidecar.fetch("request_key") ], { sidecar: sidecar, body_path: sidecar_path.delete_suffix(".meta.json") + ".json" } ]
        end
      end

      def get(source, request_key)
        recording = @recordings.fetch([ source, request_key ]) { raise UnknownRequest, "No recording for #{source} #{request_key}" }
        Response.new(status: recording[:sidecar].fetch("http_status"), headers: recording[:sidecar].fetch("headers"), body: File.binread(recording[:body_path]))
      end
    end
  end
end
