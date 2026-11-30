module Api
  module V1
    class DocketsController < BaseController
      def index
        after = integer_param(:after, default: 0, range: 0..)
        agency = choice_param(:agency, Rails.application.config_for(:agencies).keys.map(&:to_s))
        status = choice_param(:status, Dockets::Board::STATUSES + [ "retired" ])
        dockets = Dockets::Docket.where("id > ?", after).order(:id).limit(integer_param(:limit, default: 50, range: 1..200))
        dockets = dockets.where(agency: agency) if agency
        dockets = dockets.where(status: status) if status
        dockets = dockets.to_a
        render json: { dockets: dockets.map { |docket| docket_json(docket) }, next_after: dockets.last&.id || after }
      end

      def show
        docket = Dockets::Docket.find(params[:id])
        links = docket.docket_claims.includes(:claim).sort_by { |link| link.claim.source_id }
        render json: docket_json(docket).merge(links: links.map { |link| link_json(link) })
      end

      private

      def docket_json(docket)
        {
          id: docket.id, key: docket.key, agency: docket.agency, title: docket.title, status: docket.status, rule: docket.rule,
          plan_closes_at: docket.plan_closes_at&.utc&.iso8601, plan_precision: docket.plan_precision
        }
      end

      def link_json(link)
        claim = link.claim
        {
          source: claim.source, source_id: claim.source_id, closes_at: claim.closes_at&.utc&.iso8601, closes_precision: claim.closes_precision,
          closes_raw: claim.closes_raw, closes_note: claim.closes_note, link_method: link.link_method, set_aside_reason: link.set_aside_reason, fetch_id: claim.fetch_id
        }
      end
    end
  end
end
