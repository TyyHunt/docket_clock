import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["status"]

  search() {
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => this.element.requestSubmit(), 300)
  }

  cancel() {
    clearTimeout(this.timeout)
  }

  count(event) {
    if (event.target.id !== "board") return

    const shown = event.target.querySelectorAll("tbody tr").length
    this.statusTarget.textContent = `${shown} ${shown === 1 ? "docket" : "dockets"} shown`
  }
}
