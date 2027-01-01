import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["menu", "trigger", "payload", "status"]

  toggle() {
    this.menuTarget.hidden ? this.open() : this.close()
  }

  triggerKeydown(event) {
    if (["ArrowDown", "Enter", " "].includes(event.key)) {
      event.preventDefault()
      this.open()
      this.menuItems()[0]?.focus()
    }
  }

  menuKeydown(event) {
    const items = this.menuItems()
    const index = items.indexOf(document.activeElement)

    if (event.key === "Escape") {
      event.preventDefault()
      this.close()
      this.triggerTarget.focus()
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      items[(index + (event.key === "ArrowDown" ? 1 : items.length - 1)) % items.length]?.focus()
    }
  }

  async copyList() {
    await this.copy(this.listText())
  }

  async copyJson() {
    await this.copy(JSON.stringify(this.schedule(), null, 2))
  }

  open() {
    this.menuTarget.hidden = false
    this.triggerTarget.setAttribute("aria-expanded", "true")
  }

  close() {
    this.menuTarget.hidden = true
    this.triggerTarget.setAttribute("aria-expanded", "false")
  }

  schedule() {
    return JSON.parse(this.payloadTarget.textContent)
  }

  listText() {
    const schedule = this.schedule()
    const lines = [ `${schedule.date} schedule (${schedule.timezone})` ]

    schedule.rails.forEach((rail) => {
      lines.push("", rail.name)
      rail.slots.forEach((slot) => {
        const talk = [ slot.speaker, slot.session_format ].filter(Boolean).join(" · ")
        const gaps = [ slot.buffer_before_minutes ? `${slot.buffer_before_minutes} min before` : null, slot.buffer_after_minutes ? `${slot.buffer_after_minutes} min after` : null ].filter(Boolean).join(", ")
        lines.push(`${slot.starts_at}–${slot.ends_at} | ${slot.duration_minutes} min | ${slot.title}${talk ? ` | ${talk}` : ""}${gaps ? ` | ${gaps}` : ""}`)
      })
    })

    return lines.join("\n")
  }

  async copy(text) {
    try {
      if (navigator.clipboard?.writeText) {
        await navigator.clipboard.writeText(text)
      } else {
        this.copyWithSelection(text)
      }
      this.statusTarget.textContent = "Copied to clipboard"
      this.close()
      this.triggerTarget.focus()
    } catch (_error) {
      try {
        this.copyWithSelection(text)
        this.statusTarget.textContent = "Copied to clipboard"
        this.close()
        this.triggerTarget.focus()
      } catch (_fallbackError) {
        this.statusTarget.textContent = "Copy failed. Select the schedule and copy it manually."
        this.close()
        this.triggerTarget.focus()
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

  menuItems() {
    return Array.from(this.menuTarget.querySelectorAll('[role="menuitem"]'))
  }
}
