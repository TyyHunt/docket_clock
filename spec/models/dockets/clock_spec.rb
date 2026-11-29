require "rails_helper"

RSpec.describe Dockets::Clock do
  it "reads the current time when no demo clock is set" do
    travel_to(Time.utc(2026, 11, 28, 23)) do
      expect(described_class.now).to eq(Time.utc(2026, 11, 28, 23))
    end
  end

  it "reads the demo clock when the settings row holds one" do
    Dockets::Setting.create!(demo_clock: Time.utc(2026, 11, 27, 20, 37))

    expect(described_class.now).to eq(Time.utc(2026, 11, 27, 20, 37))
  end
end
