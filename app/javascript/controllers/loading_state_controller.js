import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["indicator"]

  show() {
    this.indicatorTarget.hidden = false
    this.element.setAttribute("aria-busy", "true")
  }
}
