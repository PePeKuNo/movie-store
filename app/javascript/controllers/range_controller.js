import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["slider", "number"]

  fromSlider() {
    this.numberTarget.value = this.sliderTarget.value
    this.numberTarget.dispatchEvent(new Event("input", { bubbles: true }))
  }

  fromNumber() {
    this.sliderTarget.value = this.numberTarget.value
  }
}
