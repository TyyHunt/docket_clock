require "rails_helper"

RSpec.describe "Page structure", type: :request do
  fixtures :users

  before do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
  end

  def html
    Capybara.string(response.body)
  end

  def sign_in
    post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" }
  end

  def pages
    docket = Dockets::Docket.find_by!(key: "CMS-2026-3533")
    [ "/", "/dockets/#{docket.id}", "/sources", "/fetches/#{Sources::Fetch.last.id}", "/events", "/session/new", "/passwords/new",
      "/passwords/#{users(:demo).password_reset_token}/edit" ]
  end

  def problems(path)
    get path
    page = html
    found = []
    found << "no lang" unless page.has_css?("html[lang=en]", visible: :all)
    found << "#{page.all("h1").size} h1" unless page.all("h1").size == 1
    found << "skip link is not first" unless page.first("a, button, input, select, textarea", minimum: 0)&.[](:href) == "#main"
    found << "no main#main[tabindex=-1]" unless page.has_css?("main#main[tabindex='-1']")
    found << "a table has no caption" unless page.all("table").all? { |table| table.has_css?("caption") }
    found << "a th has no scope" unless page.all("th").all? { |cell| %w[col row].include?(cell[:scope]) }
    found << "a positive tabindex" if page.all("[tabindex]").any? { |element| element[:tabindex].to_i.positive? }
    page.all("input:not([type=hidden]):not([type=submit]), select, textarea").each do |control|
      found << "#{control[:name]} has no label" unless control[:"aria-label"] || page.has_css?("label[for='#{control[:id]}']")
    end
    found.map { |problem| "#{path}: #{problem}" }
  end

  it "gives every page a language, one h1, a skip link to main, captioned tables with scoped headers and labelled controls" do
    expect(pages.flat_map { |path| problems(path) }).to eq([])
  end

  it "does the same for the signed-in token pages" do
    sign_in
    post "/api_tokens", params: { api_token: { name: "Consumer" } }

    expect(problems("/api_tokens")).to eq([])
    expect(response.body).to include("Consumer")
  end

  it "announces the replay clock when a capture step changes it" do
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.utc(2026, 11, 28, 23) })

    get "/"

    expect(html).to have_css("[aria-label=Replay] [role=status]", text: "The clock is stopped at Nov 28, 2026, 6:00 p.m. Eastern")
  end

  it "announces a sign-in alert and notice" do
    post "/session", params: { email_address: "demo@example.com", password: "wrong" }
    follow_redirect!

    expect(html).to have_css("#alert[role=alert]")

    post "/passwords", params: { email_address: "demo@example.com" }
    follow_redirect!

    expect(html).to have_css("#notice[role=status]")
  end
end
