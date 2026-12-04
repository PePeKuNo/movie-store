import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["details"]
  static classes = ["open"]

  toggle() {
    const open = this.detailsTarget.hidden
    this.detailsTarget.hidden = !open
    this.element.classList.toggle(this.openClass, open)
    if (!open) this.element.querySelectorAll("video").forEach((video) => video.pause())
  }
}
