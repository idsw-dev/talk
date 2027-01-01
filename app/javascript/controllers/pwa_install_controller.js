import { Controller } from "@hotwired/stimulus"

let installPrompt = null
let workerRegistration = null

export default class extends Controller {
  static targets = ["panel", "install", "instructions", "status"]

  connect() {
    this.refresh()
    if (window.isSecureContext && "serviceWorker" in navigator && !workerRegistration) {
      workerRegistration = navigator.serviceWorker.register("/service-worker.js", { scope: "/" }).catch(() => {
        workerRegistration = null
        this.message("App setup needs a connection. Reconnect and reload this page.")
      })
    }
  }

  offer(event) {
    event.preventDefault()
    installPrompt = event
    this.refresh()
  }

  async install() {
    if (!installPrompt) {
      if (this.hasInstructionsTarget) this.instructionsTarget.showModal()
      return
    }
    const prompt = installPrompt
    installPrompt = null
    try {
      await prompt.prompt()
      const choice = await prompt.userChoice
      this.message(choice.outcome === "accepted" ? "Installation started. Open IDSW Talk from your home screen." : "You can add the app later from your browser menu.")
    } catch {
      if (this.hasInstructionsTarget) this.instructionsTarget.showModal()
    }
    this.refresh()
  }

  installed() {
    installPrompt = null
    if (this.hasInstructionsTarget && this.instructionsTarget.open) this.instructionsTarget.close()
    if (this.hasPanelTarget) this.panelTarget.hidden = true
  }

  close() {
    if (this.hasInstructionsTarget) this.instructionsTarget.close()
  }

  refresh() {
    const standalone = window.matchMedia("(display-mode: standalone)").matches || navigator.standalone === true
    if (this.hasPanelTarget) this.panelTarget.hidden = standalone
    if (this.hasInstallTarget) this.installTarget.textContent = installPrompt ? "Install app" : "Add to Home Screen"
  }

  message(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }
}
