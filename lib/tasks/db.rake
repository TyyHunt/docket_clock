namespace :db do
  desc "Stop when the PostgreSQL server is older than 17"
  task check_version: :environment do
    version = ActiveRecord::Base.with_connection(&:database_version)
    abort "PostgreSQL 17 or newer is required; this server runs #{version / 10_000}." if version < 170_000
  end
end
