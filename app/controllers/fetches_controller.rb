class FetchesController < ApplicationController
  allow_unauthenticated_access

  def show
    @fetch = Sources::Fetch.find(params[:id])
  end
end
