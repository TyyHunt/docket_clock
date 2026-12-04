require "rails_helper"
require "rake"

RSpec.describe "db:check_version" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("db:check_version") }

  let(:task) { Rake::Task["db:check_version"] }

  it "stops on a server older than PostgreSQL 17" do
    allow(ActiveRecord::Base.lease_connection).to receive(:database_version).and_return(160_004)

    expect { task.execute }.to raise_error(SystemExit).and output("PostgreSQL 17 or newer is required; this server runs 16.\n").to_stderr
  end

  it "passes on this server" do
    expect { task.execute }.not_to raise_error
  end
end
