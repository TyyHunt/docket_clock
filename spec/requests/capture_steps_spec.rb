require "rails_helper"

RSpec.describe "Replaying captures", type: :request do
  fixtures :users

  let(:root) { Pathname(Dir.mktmpdir) }
  let(:first) { Time.utc(2026, 12, 15, 21) }
  let(:second) { Time.utc(2026, 12, 15, 23) }
  let(:third) { Time.utc(2026, 12, 16, 5) }

  before do
    stub_const("Demo::ROOT", root)
    [ first, second, third ].each { |time| root.join(time.strftime("%Y-%m-%dT%H%M%SZ")).mkpath }
    root.join("README").write("not a capture")
    travel_to(first)
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22)))
  end

  after { FileUtils.rm_rf(root) }

  def stop_clock_at(time)
    Dockets::Setting.upsert({ id: 1, demo_clock: time })
  end

  def sign_in
    post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" }
  end

  def html
    Capybara.string(response.body)
  end

  def docket
    Dockets::Docket.find_by!(key: "CMS-2026-3533")
  end

  it "shows everyone the stopped clock and its capture, and only a signed-in person the buttons" do
    stop_clock_at(second)

    get "/"

    expect(html.find("[aria-label=Replay] [role=status]").text.squish).to eq("Replaying captures. The clock is stopped at Dec 15, 2026, 6:00 p.m. Eastern, capture 2 of 3.")
    expect(html).to have_no_button("Previous capture")
    expect(html).to have_no_button("Next capture")

    sign_in
    get "/"

    expect(html).to have_button("Previous capture")
    expect(html).to have_button("Next capture")
  end

  it "offers no Previous capture at the first capture and no Next capture at the last" do
    sign_in
    stop_clock_at(first)
    get "/"

    expect(html).to have_no_button("Previous capture")
    expect(html).to have_button("Next capture")

    stop_clock_at(third)
    get "/"

    expect(html).to have_button("Previous capture")
    expect(html).to have_no_button("Next capture")
  end

  it "shows no replay outside a replay" do
    get "/"

    expect(html).to have_no_css("[aria-label=Replay]")
  end

  it "moves the clock to the next capture, plans every docket again, and sends the browser back to the exact page it came from" do
    sign_in
    stop_clock_at(first)

    post "/capture_steps", params: { step: "next" }, headers: { "Referer" => "http://www.example.com/?agency=CMS&status=&q=" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to eq("http://www.example.com/?agency=CMS&status=&q=")
    expect(Dockets::Clock.now).to eq(second)
    expect(docket).to have_attributes(status: "single_source", plan_closes_at: Time.utc(2026, 12, 16, 4, 59, 59))
    expect(Dockets::Event.order(:id).last).to have_attributes(kind: "docket.deadline_changed", occurred_at: second)
  end

  it "moves the clock back to the previous capture and plans every docket again" do
    sign_in
    stop_clock_at(second)
    Dockets.replan

    post "/capture_steps", params: { step: "previous" }

    expect(response).to redirect_to("/")
    expect(response).to have_http_status(:see_other)
    expect(Dockets::Clock.now).to eq(first)
    expect(docket).to have_attributes(status: "hour_differs", plan_closes_at: Time.utc(2026, 12, 15, 22))
  end

  it "keeps the clock at the last capture when there is no next one" do
    sign_in
    stop_clock_at(third)

    expect { post "/capture_steps", params: { step: "next" } }.not_to change(Dockets::Event, :count)

    expect(response).to have_http_status(:see_other)
    expect(Dockets::Clock.now).to eq(third)
  end

  it "sends a signed-out person to sign in, and leaves the clock alone" do
    stop_clock_at(first)

    post "/capture_steps", params: { step: "next" }

    expect(response).to redirect_to("/session/new")
    follow_redirect!
    expect(html).to have_css("#alert", text: "Sign in to replay captures.")
    expect(Dockets::Clock.now).to eq(first)
  end

  it "answers 404 when no capture is being replayed" do
    sign_in

    post "/capture_steps", params: { step: "next" }

    expect(response).to have_http_status(:not_found)
    expect(Dockets::Setting.pick(:demo_clock)).to be_nil
  end

  it "answers 400 for a step it does not know" do
    sign_in
    stop_clock_at(first)

    post "/capture_steps", params: { step: "last" }

    expect(response).to have_http_status(:bad_request)
    expect(Dockets::Clock.now).to eq(first)
  end
end
