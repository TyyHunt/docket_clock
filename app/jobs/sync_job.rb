class SyncJob < ApplicationJob
  limits_concurrency to: 1, key: ->(source, mode) { "#{source}:#{mode}" }, duration: 15.minutes, on_conflict: :discard
  retry_on Sources::Unavailable, attempts: 3, wait: :polynomially_longer

  def perform(source, mode)
    Sources.sync(source, mode)
  end
end
