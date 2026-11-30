require "rails_helper"

RSpec.describe "Why this date panel", type: :system do
  before do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
  end

  it "opens on Enter with focus on its heading, and closes on Esc with focus back on the docket's link" do
    visit "/"

    tab_to("CMS-2026-3533")
    press(:enter)

    expect(page).to have_css("#why_this_date h2:focus", text: "Why this date: CMS-2026-3533")
    expect(page).to have_no_css("[role=status]", text: "shown")

    press(:escape)

    expect(page).to have_css("#why_this_date", text: "Choose a docket to see why its date was chosen.")
    expect(page).to have_css("a[data-docket-id]:focus", text: "CMS-2026-3533")
  end

  it "still closes on Esc when its controller connects to an open panel, as when Turbo restores a cached page" do
    visit "/"
    tab_to("CMS-2026-3533")
    press(:enter)
    expect(page).to have_css("#why_this_date h2:focus")

    page.evaluate_async_script(<<~JS)
      const [frame, done] = [document.getElementById("why_this_date"), arguments[0]]
      frame.removeAttribute("data-controller")
      setTimeout(() => { frame.setAttribute("data-controller", "panel"); setTimeout(done) })
    JS
    press(:escape)

    expect(page).to have_css("#why_this_date", exact_text: "Choose a docket to see why its date was chosen.")
  end

  it "leaves the panel open and focus in place when Esc is pressed in Search" do
    visit "/"
    tab_to("CMS-2026-3533")
    press(:enter)
    expect(page).to have_css("#why_this_date h2:focus")

    find_field("Search").click
    press(:escape)

    expect(page).to have_css("input#q:focus")
    expect(page).to have_css("#why_this_date h2", text: "Why this date: CMS-2026-3533")
  end

  it "says when a docket cannot be loaded, and links to its page" do
    detailed = Rails.application.env_config["action_dispatch.show_detailed_exceptions"]
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = false
    visit "/"
    page.execute_script("document.querySelector('a[data-docket-id]').href = '/dockets/0'")

    click_link "CMS-2026-3533"

    expect(page).to have_css("#why_this_date [role=alert]", text: "Could not load this docket. Open its page.")
    expect(page).to have_link("Open its page.", href: %r{/dockets/0\z})
  ensure
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = detailed
  end
end
