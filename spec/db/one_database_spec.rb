require "rails_helper"

RSpec.describe "One database" do
  it "holds the Solid Queue and Solid Cache tables in the primary database" do
    expect(ActiveRecord::Base.with_connection(&:tables)).to include("solid_queue_jobs", "solid_queue_recurring_tasks", "solid_cache_entries")
  end

  it "configures production with the primary database alone" do
    expect(ActiveRecord::Base.configurations.configs_for(env_name: "production").map(&:name)).to eq([ "primary" ])
  end
end
