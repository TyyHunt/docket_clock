class SyncJob < ApplicationJob
  limits_concurrency to: 1, key: ->(source, mode, _targets = nil) { "#{source}:#{mode}" }, duration: 15.minutes, on_conflict: :discard
  retry_on Sources::Unavailable, attempts: 3, wait: :polynomially_longer

  def perform(source, mode, targets = nil)
    missed = Sources.sync(source, mode, targets: targets)
    SyncJob.perform_later("regulations_gov", "sweep", missed) if missed.any?
  end
end
