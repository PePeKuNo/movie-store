import { Controller } from "@hotwired/stimulus"

const DEBOUNCE_MS = 300

export default class extends Controller {
  static targets = ["seed"]

  connect() {
    this.onFrameLoad = (event) => {
      if (event.target.id === "results") window.scrollTo({ top: 0 })
    }
    document.addEventListener("turbo:before-frame-render", this.onFrameLoad)
  }

  disconnect() {
    document.removeEventListener("turbo:before-frame-render", this.onFrameLoad)
    clearTimeout(this.timer)
  }

  queue(event) {
    if (event.target.type === "range") return
    if (event.target === this.seedTarget) this.seedTarget.value = this.seedTarget.value.replace(/\D/g, "")
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.submit(), event.type === "change" ? 0 : DEBOUNCE_MS)
  }

  randomSeed() {
    // 52 random bits: above the required 48 and still exact in a JS number.
    const [hi, lo] = crypto.getRandomValues(new Uint32Array(2))
    this.seedTarget.value = String((hi & 0xfffff) * 2 ** 32 + lo)
    this.submit()
  }

  submit() {
    clearTimeout(this.timer)
    const key = new URLSearchParams(new FormData(this.element)).toString()
    if (key === this.lastKey) return
    this.lastKey = key
    this.element.requestSubmit()
  }
}
