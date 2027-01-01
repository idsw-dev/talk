import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["addButton", "container", "counter", "destroyField", "row", "template"]
  static values = {
    label: String,
    max: Number
  }

  connect() {
    this.nextRecordIndex = this.rowTargets.length
    this.nextPosition = this.highestPosition() + 1
    this.update()
  }

  add() {
    if (this.maxValue && this.activeRowCount() >= this.maxValue) return

    const key = String(this.nextRecordIndex++)
    this.containerTarget.insertAdjacentHTML("beforeend", this.templateTarget.innerHTML.replaceAll("NEW_RECORD", key))
    this.rowTargets.at(-1).querySelector("input[name$='[position]']").value = this.nextPosition++
    this.update()
  }

  remove(event) {
    const row = event.target.closest("[data-nested-rows-target='row']")
    if (!row) return

    const destroyField = row.querySelector("[data-nested-rows-target='destroyField']")
    if (row.dataset.persisted === "true" && destroyField) {
      destroyField.value = "1"
      row.hidden = true
    } else {
      row.remove()
    }

    this.update()
  }

  update() {
    const count = this.activeRowCount()
    const max = this.maxValue
    const label = this.labelValue || "rows"

    if (this.hasCounterTarget) {
      this.counterTarget.textContent = max ? `${count} of ${max} ${label}` : `${count} ${label}`
    }

    if (this.hasAddButtonTarget && max) {
      this.addButtonTarget.disabled = count >= max
    }
  }

  activeRowCount() {
    return this.rowTargets.filter((row) => {
      const destroyField = row.querySelector("[data-nested-rows-target='destroyField']")
      return !row.hidden && (!destroyField || destroyField.value !== "1")
    }).length
  }

  highestPosition() {
    return this.rowTargets.reduce((highest, row) => {
      const value = Number(row.querySelector("input[name$='[position]']")?.value)
      return Number.isFinite(value) ? Math.max(highest, value) : highest
    }, -1)
  }
}
