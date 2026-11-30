module Api
  module V1
    class EventsController < BaseController
      def index
        after = integer_param(:after, default: 0, range: 0..)
        events = Dockets::Event.where("id > ?", after).order(:id).limit(integer_param(:limit, default: 100, range: 1..500)).to_a
        @api_token.update_columns(last_event_id: after)
        render json: {
          events: events.map { |event| { id: event.id, kind: event.kind, occurred_at: event.occurred_at.utc.iso8601, **event.payload.symbolize_keys } },
          next_after: events.last&.id || after,
          head: Dockets::Event.maximum(:id) || 0
        }
      end
    end
  end
end
