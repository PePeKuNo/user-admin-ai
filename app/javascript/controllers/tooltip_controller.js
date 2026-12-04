import { Controller } from "@hotwired/stimulus"

// Bootstrap tooltip (bootstrap.bundle is loaded globally in the layout).
export default class extends Controller {
  connect() {
    this.tooltip = new window.bootstrap.Tooltip(this.element, { animation: false })
  }

  disconnect() {
    this.tooltip.dispose()
  }
}
