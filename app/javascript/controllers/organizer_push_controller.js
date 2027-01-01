import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["status", "enable", "disable"]
  static values = { publicKey: String, url: String }

  async connect() {
    this.enableTarget.hidden = true
    this.disableTarget.hidden = true
    if (!this.publicKeyValue) return this.message("Push notifications need server configuration.")
    if (!window.isSecureContext || !("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
      return this.message("This browser cannot use push here. On iPhone or iPad, open this app from the Home Screen.")
    }
    try {
      const registration = await navigator.serviceWorker.getRegistration("/")
      const subscription = await registration?.pushManager.getSubscription()
      const response = await this.request(this.urlValue)
      const data = await response.json()
      this.currentId = data.subscriptions.find(item => item.endpoint === subscription?.endpoint)?.id
      this.showState(Boolean(this.currentId))
    } catch {
      this.message("Sign in with organizer access, then reload to manage notifications.")
    }
  }

  async enable() {
    this.enableTarget.disabled = true
    try {
      // Ask directly from the button gesture, before awaiting registration work.
      const permission = await Notification.requestPermission()
      if (permission !== "granted") {
        this.message("Notifications are not allowed. Change this site’s browser permission to enable them.")
        return
      }
      await navigator.serviceWorker.register("/service-worker.js", { scope: "/" })
      const registration = await navigator.serviceWorker.ready
      let subscription = await registration.pushManager.getSubscription()
      const key = this.publicKeyBytes()
      const oldKey = subscription?.options?.applicationServerKey
      if (subscription && (!oldKey || !this.sameBytes(new Uint8Array(oldKey), key))) {
        await subscription.unsubscribe()
        subscription = null
      }
      subscription ||= await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key })
      const json = subscription.toJSON()
      const response = await this.request(this.urlValue, "POST", { subscription: {
        endpoint: json.endpoint, p256dh: json.keys.p256dh, auth_key: json.keys.auth, vapid_public_key: this.publicKeyValue
      } })
      this.currentId = (await response.json()).id
      this.showState(true)
    } catch (error) {
      this.message(error.message || "Notifications could not be enabled. Please try again.")
    } finally {
      this.enableTarget.disabled = false
    }
  }

  async disable() {
    this.disableTarget.disabled = true
    try {
      // Remove server permission first. A revoked browser endpoint is no longer used.
      await this.request(`${this.urlValue}/${this.currentId}`, "DELETE")
      const registration = await navigator.serviceWorker.getRegistration("/")
      await (await registration?.pushManager.getSubscription())?.unsubscribe()
      this.currentId = null
      this.showState(false)
    } catch {
      this.message("Notifications could not be disabled. Sign in and try again.")
    } finally {
      this.disableTarget.disabled = false
    }
  }

  async request(url, method = "GET", body) {
    const response = await fetch(url, { method, credentials: "same-origin", headers: {
      Accept: "application/json", "Content-Type": "application/json",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || ""
    }, body: body ? JSON.stringify(body) : undefined })
    if (!response.ok || response.redirected) throw new Error("Check organizer access and notification settings, then try again.")
    return response
  }

  publicKeyBytes() {
    const value = this.publicKeyValue.replace(/-/g, "+").replace(/_/g, "/")
    const padded = value + "=".repeat((4 - value.length % 4) % 4)
    return Uint8Array.from(atob(padded), char => char.charCodeAt(0))
  }

  sameBytes(first, second) {
    return first.length === second.length && first.every((value, index) => value === second[index])
  }

  showState(enabled) {
    this.enableTarget.hidden = enabled
    this.disableTarget.hidden = !enabled
    this.message(enabled ? "Notifications are enabled on this device for your current organizer session." : "Notifications are off on this device.")
  }

  message(text) {
    this.statusTarget.textContent = text
  }
}
