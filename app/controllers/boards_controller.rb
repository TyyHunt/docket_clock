class BoardsController < ApplicationController
  allow_unauthenticated_access
  def show
    @board = Dockets.board(agency: params[:agency].presence_in(Dockets::AGENCIES), status: params[:status].presence_in(Dockets::Board::STATUSES), query: params[:q].to_s.strip.presence)
    @reads = Sources.last_good_reads
    @stale = @reads.select { |_source, at| at.nil? || at < @board.now - Sources::STALE_AFTER }
    @captures = Demo.new.capture_times if Dockets::Setting.pick(:demo_clock)
  end
end
