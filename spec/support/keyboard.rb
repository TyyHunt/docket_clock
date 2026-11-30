module Keyboard
  def focused
    page.evaluate_script("(element => element.id || element.value || element.textContent.trim())(document.activeElement)")
  end

  def press(key)
    page.driver.browser.action.send_keys(key).perform
  end

  def tab_to(target)
    30.times do
      break if focused == target

      press(:tab)
    end
    expect(focused).to eq(target)
  end
end
