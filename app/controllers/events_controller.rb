class EventsController < ApplicationController
  allow_unauthenticated_access

  def index
    @events = Dockets::Event.order(id: :desc).limit(100).to_a
    @tokens = Current.user.api_tokens.where(revoked_at: nil).order(:created_at, :id) if authenticated?
  end
end
