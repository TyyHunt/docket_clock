require "rails_helper"

RSpec.describe "Colour contrast" do
  def palette
    Rails.root.join("app/assets/tailwind/application.css").read.scan(/--color-([a-z-]+):\s*(#\h{6});/).to_h
  end

  def pairs
    [
      [ "ink", "paper", 4.5 ],
      [ "muted", "paper", 4.5 ],
      [ "alert", "paper", 4.5 ],
      [ "alert", "alert-bg", 4.5 ],
      [ "notice", "notice-bg", 4.5 ],
      [ "ink", "warning", 4.5 ],
      [ "warning-edge", "warning", 3 ],
      [ "on-action", "action", 4.5 ],
      [ "on-action", "action-hover", 4.5 ],
      [ "edge", "paper", 3 ],
      [ "focus", "paper", 3 ]
    ]
  end

  def luminance(hex)
    channels = hex.delete("#").scan(/../).map { |pair| pair.to_i(16) / 255.0 }
    linear = channels.map { |channel| channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055)**2.4 }
    linear.zip([ 0.2126, 0.7152, 0.0722 ]).sum { |channel, weight| channel * weight }
  end

  def ratio(foreground, background)
    lighter, darker = [ luminance(foreground), luminance(background) ].sort.reverse
    (lighter + 0.05) / (darker + 0.05)
  end

  it "computes a ratio as WCAG 2.1 does" do
    expect(ratio("#000000", "#ffffff")).to eq(21)
    expect(ratio("#1d4ed8", "#ffffff").round(2)).to eq(6.70)
  end

  it "gives every text colour at least 4.5:1 and every border and the focus ring at least 3:1 on the colour behind it" do
    failures = pairs.filter_map do |foreground, background, minimum|
      found = ratio(palette.fetch(foreground), palette.fetch(background))
      "#{foreground} on #{background}: #{found.round(2)}:1, needs #{minimum}:1" if found < minimum
    end

    expect(failures).to be_empty
  end

  it "draws the focus ring in #1d4ed8" do
    expect(palette.fetch("focus")).to eq("#1d4ed8")
  end

  it "checks every colour in the palette in at least one pair" do
    expect(palette.keys.sort).to eq(pairs.flat_map { |foreground, background, _minimum| [ foreground, background ] }.uniq.sort)
  end

  it "uses no colour outside the palette in any view" do
    families = %w[slate gray zinc neutral stone red orange amber yellow lime green emerald teal cyan sky blue indigo violet purple fuchsia pink rose]
    pattern = /\b(?:text|bg|border|outline|ring|decoration|fill|stroke|divide|accent|caret)-(?:(?:#{families.join("|")})-\d{2,3}|black|white)\b/
    used = Rails.root.glob("app/views/**/*.erb").flat_map { |path| path.read.scan(pattern).map { |match| "#{path.relative_path_from(Rails.root)}: #{match}" } }

    expect(used).to be_empty
  end
end
