require "rails_helper"

RSpec.describe "Keyboard", type: :system do
  fixtures :users

  before do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
  end

  def focus_ring
    page.evaluate_script("(style => [style.outlineStyle, style.outlineWidth, style.outlineColor])(getComputedStyle(document.activeElement))")
  end

  def rings_on_the_next(stops)
    Array.new(stops) do
      press(:tab)
      [ focused, focus_ring ]
    end
  end

  it "skips to the main content from the first Tab" do
    visit "/"

    press(:tab)

    expect(focused).to eq("Skip to content")
    expect(page.evaluate_script("document.activeElement.getBoundingClientRect().width")).to be > 1

    press(:enter)

    expect(page.evaluate_script("document.activeElement.id")).to eq("main")
  end

  it "draws one focus ring, a 3 px #1d4ed8 outline, on every control of the board" do
    visit "/"

    rings = rings_on_the_next(10)

    expect(rings.map(&:first)).to include("Skip to content", "Board", "agency", "status", "q", "Apply", "CMS-2026-3533")
    expect(rings.map(&:last).uniq).to eq([ [ "solid", "3px", "rgb(29, 78, 216)" ] ])
  end

  it "draws the same focus ring on the sign-in form, starting from the field it focuses" do
    visit "/session/new"

    rings = [ [ focused, focus_ring ] ] + rings_on_the_next(3)

    expect(rings.map(&:first)).to eq([ "email_address", "password", "Sign in", "Forgot password?" ])
    expect(rings.map(&:last).uniq).to eq([ [ "solid", "3px", "rgb(29, 78, 216)" ] ])
  end
end
