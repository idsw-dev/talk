import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source", "status"]

  async copy() {
    const text = this.sourceTarget.textContent

    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(text)
      } else {
        this.copyWithSelection(text)
      }
      this.statusTarget.textContent = "Copied"
    } catch (_error) {
      try {
        this.copyWithSelection(text)
        this.statusTarget.textContent = "Copied"
      } catch (_fallbackError) {
        this.statusTarget.textContent = "Copy failed; select the prompt manually"
      }
    }
  }

  copyWithSelection(text) {
    const input = document.createElement("textarea")
    input.value = text
    input.setAttribute("readonly", "")
    input.style.position = "fixed"
    input.style.opacity = "0"
    document.body.appendChild(input)
    input.select()
    const copied = document.execCommand("copy")
    input.remove()
    if (!copied) throw new Error("Copy command failed")
  }
}
