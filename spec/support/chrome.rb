module Chrome
  MAC_PATH = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

  def self.installed?
    File.executable?(MAC_PATH) ||
      ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, "google-chrome")) }
  end
end

Capybara.register_driver :headless_chrome_for_testing do |app|
  options = Selenium::WebDriver::Chrome::Options.new(args: [ "--headless=new", "--no-sandbox", "--window-size=1400,1400" ])
  options.browser_version = "157"
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end
