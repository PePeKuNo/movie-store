import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["poster", "status"]
  static values = { src: String, warmOnVisible: Boolean }

  // Rendering takes seconds on a small server, so start it before the click:
  // when the expanded table row becomes visible, or when a gallery card is hovered.
  connect() {
    if (!this.warmOnVisibleValue) return
    this.observer = new IntersectionObserver((entries) => {
      if (entries.some((entry) => entry.isIntersecting)) this.warm()
    })
    this.observer.observe(this.element)
  }

  disconnect() {
    clearInterval(this.timer)
    this.observer?.disconnect()
  }

  warm() {
    if (this.warmed) return
    this.warmed = true
    this.observer?.disconnect()
    fetch(this.srcValue, { method: "HEAD" }).catch(() => {})
  }

  posterFailed() {
    this.element.classList.add("no-poster")
  }

  play(event) {
    event.stopPropagation()
    if (this.video) return this.video.play()

    this.element.classList.add("is-loading")
    const started = Date.now()
    const tick = () => {
      const seconds = Math.round((Date.now() - started) / 1000)
      this.statusTarget.textContent = `Cutting the trailer… ${seconds}s`
    }
    tick()
    this.timer = setInterval(tick, 1000)
    const video = document.createElement("video")
    Object.assign(video, { src: this.srcValue, controls: true, autoplay: true, playsInline: true, poster: this.posterTarget.src })
    video.addEventListener("playing", () => {
      clearInterval(this.timer)
      this.element.classList.remove("is-loading")
      this.statusTarget.textContent = ""
    }, { once: true })
    video.addEventListener("error", () => {
      clearInterval(this.timer)
      this.element.classList.remove("is-loading")
      this.element.classList.add("is-error")
      this.statusTarget.textContent = "Trailer unavailable"
    })
    video.addEventListener("click", (e) => e.stopPropagation())
    this.posterTarget.replaceWith(video)
    this.element.classList.add("is-playing")
    this.video = video
  }
}
