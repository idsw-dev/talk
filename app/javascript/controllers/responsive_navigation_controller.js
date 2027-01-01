import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  initialize() {
    this.reset = this.reset.bind(this)
  }

  connect() {
    this.mobileQuery = window.matchMedia("(max-width: 820px)")
    this.mobileQuery.addEventListener("change", this.reset)
  }

  disconnect() {
    this.mobileQuery.removeEventListener("change", this.reset)
  }

  reset() {
    this.element.querySelector(".nav-menu").open = false
    this.element.querySelectorAll(".desktop-nav .nav-group").forEach((group) => {
      group.open = false
    })
  }
}
