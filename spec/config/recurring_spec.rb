require "rails_helper"

RSpec.describe "config/recurring.yml" do
  def tasks(env)
    Rails.application.config_for(:recurring, env: env).map { |key, options| SolidQueue::RecurringTask.from_configuration(key, **options) }
  end

  %w[development production].each do |env|
    it "parses every #{env} entry into a valid recurring task" do
      expect(tasks(env).map { |task| [ task.key, task.valid? ] }).to include([ "federal_register_window", true ], [ "regulations_gov_window", true ])
      expect(tasks(env).reject(&:valid?).map(&:key)).to eq([])
    end
  end

  it "reads the Federal Register window at minute 7 and the Regulations.gov window at minute 37" do
    expect(tasks("production").to_h { |task| [ task.key, [ task.class_name, task.arguments, task.schedule ] ] }).to include(
      "federal_register_window" => [ "SyncJob", [ "federal_register", "window" ], "7 * * * *" ],
      "regulations_gov_window" => [ "SyncJob", [ "regulations_gov", "window" ], "37 * * * *" ]
    )
  end
end
