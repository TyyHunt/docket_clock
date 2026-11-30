import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { placeholder: String }

  focus() {
    this.element.querySelector("h2[tabindex='-1']")?.focus()
  }

  close(event) {
    const docket = this.element.querySelector("[data-docket-id]")
    if (!docket || event.target.closest("input, select, textarea")) return

    const message = document.createElement("p")
    message.textContent = this.placeholderValue
    this.element.replaceChildren(message)
    document.querySelector(`a[data-docket-id="${docket.dataset.docketId}"]`)?.focus()
  }

  missing(event) {
    event.preventDefault()
    const message = document.createElement("p")
    const link = document.createElement("a")
    message.setAttribute("role", "alert")
    link.href = event.detail.response.url
    link.className = "underline"
    link.textContent = "Open its page."
    message.append("Could not load this docket. ", link)
    this.element.replaceChildren(message)
  }
}
