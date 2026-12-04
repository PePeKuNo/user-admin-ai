import { Controller } from "@hotwired/stimulus"

// Checkbox selection for the users table: the header checkbox selects or
// deselects every row, toolbar buttons are enabled only when something is selected.
export default class extends Controller {
  static targets = ["all", "row", "action", "counter"]

  connect() {
    const pending = sessionStorage.getItem("assistant:pending-selection")
    sessionStorage.removeItem("assistant:pending-selection")
    JSON.parse(pending || "[]").forEach((detail) => this.select(detail))
    this.refresh()
  }

  // Selection requested by the AI assistant: { mode: replace|add|remove|clear, ids: [...] }
  apply({ detail }) {
    this.select(detail)
    this.refresh()
  }

  select({ mode, ids }) {
    const wanted = new Set((ids || []).map(String))
    this.rowTargets.forEach((checkbox) => {
      const hit = wanted.has(checkbox.value)
      if (mode === "clear") checkbox.checked = false
      else if (mode === "replace") checkbox.checked = hit
      else if (mode === "add" && hit) checkbox.checked = true
      else if (mode === "remove" && hit) checkbox.checked = false
    })
    this.rowTargets.find((checkbox) => checkbox.checked)?.scrollIntoView({ block: "nearest" })
  }

  toggleAll() {
    this.rowTargets.forEach((checkbox) => (checkbox.checked = this.allTarget.checked))
    this.refresh()
  }

  refresh() {
    const total = this.rowTargets.length
    const selected = this.rowTargets.filter((checkbox) => checkbox.checked).length

    this.allTarget.checked = total > 0 && selected === total
    this.allTarget.indeterminate = selected > 0 && selected < total
    this.actionTargets.forEach((button) => (button.disabled = selected === 0))
    this.counterTarget.textContent = selected > 0 ? `${selected} of ${total} selected` : `${total} users`
  }
}
