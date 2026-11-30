class DocketsController < ApplicationController
  allow_unauthenticated_access
  def show
    @docket = Dockets::Docket.find(params[:id])
    @links = @docket.docket_claims.includes(:claim).sort_by { |link| link.claim.source_id }
    @events = Dockets::Event.where(docket_id: @docket.id).order(:id)
    @fetches = Sources::Fetch.where(id: @links.map { |link| link.claim.fetch_id }).select(:id, :source, :mode, :fetched_at, :status).order(:fetched_at, :id)
  end
end
