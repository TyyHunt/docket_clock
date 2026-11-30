import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.placeholder = this.element.innerHTML
  }

  focus() {
    this.element.querySelector("h2[tabindex='-1']")?.focus()
  }

  close() {
    const docket = this.element.querySelector("[data-docket-id]")
    if (!docket) return

    this.element.innerHTML = this.placeholder
    document.querySelector(`a[data-docket-id="${docket.dataset.docketId}"]`)?.focus()
  }

  missing(event) {
    event.preventDefault()
    const message = document.createElement("p")
    const link = document.createElement("a")
    link.href = event.detail.response.url
    link.className = "underline"
    link.textContent = "Open its page."
    message.append("Could not load this docket. ", link)
    this.element.replaceChildren(message)
  }
}
