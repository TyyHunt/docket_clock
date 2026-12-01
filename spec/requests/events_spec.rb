require "rails_helper"

RSpec.describe "Change feed page", type: :request do
  fixtures :users

  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def html
    Capybara.string(response.body)
  end

  def sign_in
    post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" }
  end

  it "says when there are no events yet" do
    get "/events"

    expect(html).to have_text("No events yet.")
  end

  it "lists the last 100 events newest first, with the head" do
    read(*Array.new(101) { |index| regulations_gov("CMS-2026-#{4000 + index}-0001", "CMS-2026-#{4000 + index}", Time.utc(2026, 12, 16, 4, 59, 59)) })
    ids = Dockets::Event.order(:id).ids

    get "/events"

    expect(html.find("[data-head]").text.squish).to eq("Head: event #{ids.last}")
    items = html.all("#events li").map { |item| item.text.squish }
    expect(items.size).to eq(100)
    expect(items.first).to eq("#{ids.last}: Nov 28, 2026, 6:00 p.m.: opened CMS-2026-4100, One source, plan Dec 15, 2026, 11:59:59 p.m.")
    expect(items.last).to start_with("#{ids[1]}: ")
    expect(html).to have_link("CMS-2026-4100", href: "/dockets/#{Dockets::Docket.find_by!(key: "CMS-2026-4100").id}")
  end

  it "shows a signed-in person each active token's acknowledged cursor and lag" do
    read(*Array.new(3) { |index| regulations_gov("CMS-2026-#{4000 + index}-0001", "CMS-2026-#{4000 + index}", Time.utc(2026, 12, 16, 4, 59, 59)) })
    ids = Dockets::Event.order(:id).ids
    ApiToken.issue(user: users(:demo), name: "Consumer").first.update!(last_event_id: ids[0])
    ApiToken.issue(user: users(:demo), name: "Spreadsheet")
    ApiToken.issue(user: users(:demo), name: "Old").first.update!(revoked_at: Time.current)
    ApiToken.issue(user: users(:other), name: "Someone else's")
    sign_in

    get "/events"

    expect(html.all("#lag tbody tr").map { |row| row.all("th, td").map { |cell| cell.text.squish } }).to eq([
      [ "Consumer", "#{ids[0]}", "2 events behind" ],
      [ "Spreadsheet", "None", "Has not read the feed" ]
    ])
  end

  it "asks a signed-out visitor to sign in to see token lag" do
    get "/events"

    expect(html).to have_no_css("#lag")
    expect(html).to have_text("Sign in to see how far behind your tokens are.")
  end

  it "names each page in its title, in English" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    pages = {
      "/" => "Docket Clock", "/events" => "Change feed | Docket Clock",
      "/dockets/#{Dockets::Docket.sole.id}" => "CMS-2026-3533 | Docket Clock",
      "/session/new" => "Sign in | Docket Clock", "/passwords/new" => "Forgot your password? | Docket Clock"
    }

    titles = pages.keys.map do |path|
      get path
      expect(html.find("html")["lang"]).to eq("en")
      html.find("title", visible: false).text
    end
    sign_in
    get "/api_tokens"

    expect(titles).to eq(pages.values)
    expect(html.find("title", visible: false).text).to eq("API tokens | Docket Clock")
  end

  it "links the pages from the nav, and offers sign-in or sign-out" do
    get "/"
    expect(html.all("nav a").map(&:text)).to eq([ "Board", "Change feed", "Sources", "Sign in" ])

    sign_in
    get "/"
    expect(html.all("nav a, nav button").map(&:text)).to eq([ "Board", "Change feed", "Sources", "API tokens", "Sign out" ])
  end
end
