import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["proposal", "count", "selectAll", "clear"]

  connect() {
    this.clear()
  }

  selectAll() {
    this.proposalTargets.forEach((input) => { input.checked = true })
    this.update()
  }

  clear() {
    this.proposalTargets.forEach((input) => { input.checked = false })
    this.update()
  }

  update() {
    const selected = this.proposalTargets.filter((input) => input.checked).length
    this.countTargets.forEach((output) => {
      output.textContent = `${selected} of ${this.proposalTargets.length} filtered talks selected`
    })
    this.selectAllTargets.forEach((button) => { button.disabled = selected === this.proposalTargets.length })
    this.clearTargets.forEach((button) => { button.disabled = selected === 0 })
  }
}
