require "rails_helper"

RSpec.describe "Replaying captures", type: :system do
  fixtures :users

  let(:root) { Pathname(Dir.mktmpdir) }

  after { FileUtils.rm_rf(root) }

  it "steps to the next capture by morphing the board in place, keeping its filters and scroll" do
    stub_const("Demo::ROOT", root)
    %w[2026-12-15T210000Z 2026-12-15T230000Z].each { |name| root.join(name).mkpath }
    travel_to(Time.utc(2026, 12, 15, 21))
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.utc(2026, 12, 15, 21) })
    read(*Array.new(30) { |index| regulations_gov("CMS-2026-#{4000 + index}-0001", "CMS-2026-#{4000 + index}", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-#{30000 + index}") })
    read(*Array.new(30) { |index| federal_register("2026-#{30000 + index}", Time.utc(2026, 12, 15, 22)) })

    visit "/session/new"
    fill_in "Email address", with: "demo@example.com"
    fill_in "Password", with: "correct horse battery staple"
    click_button "Sign in"
    page.current_window.resize_to(1400, 700)
    select "CMS", from: "Agency"
    click_button "Apply"
    expect(page).to have_current_path("/?agency=CMS&status=&q=")
    expect(page).to have_css("tbody tr", text: "Hour differs", count: 30)

    page.execute_script("window.scrollTo(0, 600); document.querySelector('h1').kept = true; addEventListener('turbo:load', () => window.loaded = true)")
    page.execute_script("Array.from(document.querySelectorAll('button')).find((button) => button.textContent == 'Next capture').form.requestSubmit()")
    page.evaluate_async_script("const done = arguments[0]; (function wait() { window.loaded ? done() : setTimeout(wait, 20) })()")

    expect(page).to have_css("[aria-label=Replay]", text: "capture 2 of 2")
    expect(page).to have_css("tbody tr", text: "One source", count: 30)
    expect(page).to have_current_path("/?agency=CMS&status=&q=")
    expect(page).to have_select("Agency", selected: "CMS")
    expect(page.evaluate_script("window.scrollY")).to eq(600)
    expect(page.evaluate_script("document.querySelector('h1').kept")).to be(true)
  end

  it "keeps replaying on the docket's page after a step taken with its panel open" do
    stub_const("Demo::ROOT", root)
    %w[2026-12-15T210000Z 2026-12-15T230000Z].each { |name| root.join(name).mkpath }
    travel_to(Time.utc(2026, 12, 15, 21))
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.utc(2026, 12, 15, 21) })
    read(regulations_gov("CMS-2026-4000-0001", "CMS-2026-4000", Time.utc(2026, 12, 16, 4, 59, 59)))
    docket = Dockets::Docket.find_by!(key: "CMS-2026-4000")

    visit "/session/new"
    fill_in "Email address", with: "demo@example.com"
    fill_in "Password", with: "correct horse battery staple"
    click_button "Sign in"
    expect(page).to have_button("Sign out")
    page.execute_script("addEventListener('turbo:load', () => window.loaded = true)")
    click_link "CMS-2026-4000"
    page.evaluate_async_script("const done = arguments[0]; (function wait() { window.loaded ? done() : setTimeout(wait, 20) })()")
    expect(page).to have_current_path("/dockets/#{docket.id}")
    click_button "Next capture"

    expect(page).to have_css("h1", text: "CMS-2026-4000")
    expect(page).to have_css("[aria-label=Replay]", text: "capture 2 of 2")
    expect(page).to have_button("Previous capture")
  end
end
