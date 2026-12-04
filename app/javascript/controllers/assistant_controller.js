import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

const PENDING_SELECTION_KEY = "assistant:pending-selection"

// AI chat panel. Sends the question to the server, shows the answer and applies the
// table actions the assistant asked for (select rows, filter the table).
export default class extends Controller {
  static targets = ["log", "input", "send", "intro"]
  static values = { url: String, resetUrl: String }

  connect() {
    this.scrollDown()
  }

  example(event) {
    this.inputTarget.value = event.currentTarget.textContent.trim()
    this.ask()
  }

  submit(event) {
    event.preventDefault()
    this.ask()
  }

  async ask() {
    const question = this.inputTarget.value.trim()
    if (!question || this.busy) return

    this.busy = true
    this.inputTarget.value = ""
    this.setDisabled(true)
    this.addBubble("user", question)
    const pending = this.addBubble("pending", "Working on it…")

    try {
      const response = await this.request(this.urlValue, "POST", { content: question })
      const data = await response.json().catch(() => ({}))
      pending.remove()

      if (data.redirect_to) return (window.location.href = data.redirect_to)
      if (!response.ok) return this.addBubble("error", data.error || `Request failed (${response.status}).`)

      this.addBubble("assistant", data.reply)
      this.applyActions(data.actions || [])
    } catch {
      pending.remove()
      this.addBubble("error", "Network error. Check the connection and try again.")
    } finally {
      this.busy = false
      this.setDisabled(false)
      this.inputTarget.focus({ preventScroll: true })
    }
  }

  async reset() {
    const response = await this.request(this.resetUrlValue, "DELETE")
    const data = response.status === 401 ? await response.json() : {}
    if (data.redirect_to) return (window.location.href = data.redirect_to)

    this.logTarget.querySelectorAll(".assistant-bubble").forEach((bubble) => bubble.remove())
    this.inputTarget.focus({ preventScroll: true })
  }

  // A table filter changes which rows the server renders, so the page is reloaded first;
  // selections are applied after the reload (see selection controller connect()).
  applyActions(actions) {
    const selections = actions.filter((action) => action.type === "select")

    if (actions.some((action) => action.type === "filter")) {
      sessionStorage.setItem(PENDING_SELECTION_KEY, JSON.stringify(selections))
      Turbo.visit(window.location.pathname, { action: "replace" })
    } else {
      selections.forEach((detail) => window.dispatchEvent(new CustomEvent("assistant:select", { detail })))
    }
  }

  request(url, method, body) {
    return fetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]").content,
      },
      body: body && JSON.stringify(body),
    })
  }

  addBubble(kind, text) {
    const bubble = document.createElement("div")
    bubble.className = `assistant-bubble assistant-bubble-${kind}`
    bubble.textContent = text
    this.logTarget.append(bubble)
    this.scrollDown()
    return bubble
  }

  setDisabled(disabled) {
    this.inputTarget.disabled = disabled
    this.sendTarget.disabled = disabled
  }

  scrollDown() {
    this.logTarget.scrollTop = this.logTarget.scrollHeight
  }
}
