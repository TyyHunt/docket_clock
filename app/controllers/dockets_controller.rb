class DocketsController < ApplicationController
  allow_unauthenticated_access
  def show
    @docket = Dockets::Docket.find(params[:id])
    @links = @docket.links
    @events = Dockets::Event.where(docket_id: @docket.id).order(:id)
    @fetches = Sources::Fetch.where(id: @links.map { |link| link.claim.fetch_id }).select(:id, :source, :mode, :fetched_at, :status).order(:fetched_at, :id)
    @now = Dockets::Clock.now
    @captures = Demo.new.capture_times if Dockets::Setting.pick(:demo_clock)
  end
end
