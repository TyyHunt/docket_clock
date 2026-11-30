class BoardsController < ApplicationController
  allow_unauthenticated_access
  def show
    @agencies = Rails.application.config_for(:agencies).keys.map(&:to_s)
    @board = Dockets.board(agency: params[:agency].presence, status: params[:status].presence, query: params[:q].presence)
    @reads = Sources.last_good_reads
    @stale = @reads.select { |_source, at| at.nil? || at < @board.now - Sources::STALE_AFTER }
  end
end
