import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "name", "status"]
  static values = { mode: String, optionsUrl: String, verifyUrl: String, returnTo: String }

  async start() {
    if (!window.PublicKeyCredential || !navigator.credentials) {
      this.statusTarget.textContent = "This browser does not support passkeys."
      return
    }

    this.buttonTarget.disabled = true
    this.statusTarget.textContent = this.modeValue === "create" ? "Waiting for passkey enrollment…" : "Waiting for passkey verification…"

    try {
      const optionsJSON = await this.postJSON(this.optionsUrlValue, {})
      const publicKey = this.parseOptions(optionsJSON)
      const credential = this.modeValue === "create"
        ? await navigator.credentials.create({ publicKey })
        : await navigator.credentials.get({ publicKey })
      const body = {
        credential: this.credentialJSON(credential),
        return_to: this.returnToValue
      }
      if (this.hasNameTarget) body.name = this.nameTarget.value

      const result = await this.postJSON(this.verifyUrlValue, body)
      window.location.assign(result.redirect_url)
    } catch (error) {
      this.statusTarget.textContent = error.message || "The passkey operation did not complete."
      this.buttonTarget.disabled = false
    }
  }

  parseOptions(options) {
    if (this.modeValue === "create" && PublicKeyCredential.parseCreationOptionsFromJSON) {
      return PublicKeyCredential.parseCreationOptionsFromJSON(options)
    }
    if (this.modeValue === "get" && PublicKeyCredential.parseRequestOptionsFromJSON) {
      return PublicKeyCredential.parseRequestOptionsFromJSON(options)
    }

    options.challenge = this.decode(options.challenge)
    if (options.user) options.user.id = this.decode(options.user.id)
    const credentials = options.excludeCredentials || options.allowCredentials || []
    credentials.forEach((credential) => { credential.id = this.decode(credential.id) })
    return options
  }

  credentialJSON(credential) {
    if (credential.toJSON) return credential.toJSON()

    const response = {
      clientDataJSON: this.encode(credential.response.clientDataJSON)
    }
    if (credential.response.attestationObject) {
      response.attestationObject = this.encode(credential.response.attestationObject)
      response.transports = credential.response.getTransports ? credential.response.getTransports() : []
    } else {
      response.authenticatorData = this.encode(credential.response.authenticatorData)
      response.signature = this.encode(credential.response.signature)
      response.userHandle = credential.response.userHandle ? this.encode(credential.response.userHandle) : null
    }

    return {
      id: credential.id,
      rawId: this.encode(credential.rawId),
      type: credential.type,
      response,
      clientExtensionResults: credential.getClientExtensionResults()
    }
  }

  async postJSON(url, body) {
    const response = await fetch(url, {
      method: "POST",
      credentials: "same-origin",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name='csrf-token']").content
      },
      body: JSON.stringify(body)
    })
    const result = await response.json()
    if (!response.ok) throw new Error(result.error || "The server rejected the passkey operation.")
    return result
  }

  decode(value) {
    const padded = value.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(value.length / 4) * 4, "=")
    return Uint8Array.from(atob(padded), (character) => character.charCodeAt(0))
  }

  encode(buffer) {
    const bytes = new Uint8Array(buffer)
    let binary = ""
    bytes.forEach((byte) => { binary += String.fromCharCode(byte) })
    return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
  }
}
