require "spec_helper"
ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
abort("The Rails environment is running in production mode!") if Rails.env.production?
require "rspec/rails"
require_relative "support/chrome"
require_relative "support/claims"
require_relative "support/keyboard"

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end

RSpec.configure do |config|
  config.fixture_paths = [ Rails.root.join("spec/fixtures") ]
  config.use_transactional_fixtures = true
  config.filter_rails_from_backtrace!

  config.include ActiveSupport::Testing::TimeHelpers
  config.include Claims, type: :request
  config.include Claims, type: :system
  config.include Keyboard, type: :system

  config.before(:each, type: :system) do
    skip "Chrome is not installed" unless Chrome.installed?
    driven_by :headless_chrome_for_testing
  end
end
