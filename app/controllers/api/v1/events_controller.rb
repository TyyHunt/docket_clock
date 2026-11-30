module Api
  module V1
    class EventsController < BaseController
      def index
        head = Dockets::Event.maximum(:id) || 0
        after = integer_param(:after, default: 0, range: 0..head)
        events = Dockets::Event.where(id: (after + 1)..head).order(:id).limit(integer_param(:limit, default: 100, range: 1..500)).to_a
        @api_token.update_columns(last_event_id: after)
        render json: {
          events: events.map { |event| { id: event.id, kind: event.kind, occurred_at: event.occurred_at.utc.iso8601, **event.payload.symbolize_keys } },
          next_after: events.last&.id || after,
          head: head
        }
      end
    end
  end
end
