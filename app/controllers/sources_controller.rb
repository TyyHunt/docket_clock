class SourcesController < ApplicationController
  allow_unauthenticated_access

  def index
    @now = Dockets::Clock.now
    @reads = Sources.last_good_reads
    @skipped = Sources::Fetch.skipped_numbers(@now)
    @rate_limited = Sources::Fetch.where(status: "rate_limited").group(:source).maximum(:fetched_at)
    @statuses = Sources::Fetch::STATUSES
    @counts = Sources::Fetch.where(fetched_at: (@now - 24.hours)..@now).group(:source, :status).count
    @failed_jobs = SolidQueue::FailedExecution.includes(:job).order(created_at: :desc, id: :desc).limit(20)
    @fetches = Sources::Fetch.select(Sources::Fetch.column_names - %w[body]).order(fetched_at: :desc, id: :desc).limit(50)
  end
end
