module Sources
  module Transport
    class Replay
      UnknownRequest = Class.new(StandardError)
      DuplicateRecording = Class.new(StandardError)

      def initialize(dir)
        @recordings = {}
        Dir.glob(File.join(dir, "**", "*.meta.json")).sort.each do |sidecar_path|
          sidecar = JSON.parse(File.read(sidecar_path))
          key = [ sidecar.fetch("source"), sidecar.fetch("request_key") ]
          raise DuplicateRecording, "#{sidecar_path} repeats #{@recordings[key][:sidecar_path]}" if @recordings.key?(key)

          @recordings[key] = { sidecar: sidecar, sidecar_path: sidecar_path }
        end
      end

      def request_keys(source, mode)
        @recordings.filter_map { |(recorded, request_key), recording| request_key if recorded == source && recording[:sidecar]["mode"] == mode }
      end

      def get(source, request_key)
        recording = @recordings.fetch([ source, request_key ]) { raise UnknownRequest, "No recording for #{source} #{request_key}" }
        body_path = recording[:sidecar_path].delete_suffix(".meta.json") + ".json"
        Response.new(status: recording[:sidecar].fetch("http_status"), headers: recording[:sidecar].fetch("headers"), body: File.binread(body_path))
      end
    end
  end
end
