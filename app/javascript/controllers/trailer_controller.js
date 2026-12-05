import { Controller } from "@hotwired/stimulus"

// The server answers 503 while its render queue is full; such requests are simply retried.
const retryDelay = () => 3000 + Math.random() * 2000
const MAX_RETRIES = 60
const retryUrl = (url, attempt) => `${url}${url.includes("?") ? "&" : "?"}retry=${attempt}`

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
    clearTimeout(this.posterTimer)
    clearTimeout(this.videoTimer)
    this.observer?.disconnect()
  }

  warm() {
    if (this.warmed) return
    this.warmed = true
    this.observer?.disconnect()
    fetch(this.srcValue, { method: "HEAD" }).catch(() => {})
  }

  posterFailed() {
    this.posterRetries = (this.posterRetries || 0) + 1
    if (this.posterRetries > MAX_RETRIES) return this.element.classList.add("no-poster")
    const poster = this.posterTarget
    const src = poster.getAttribute("src").replace(/[?&]retry=\d+$/, "")
    this.posterTimer = setTimeout(() => { poster.src = retryUrl(src, this.posterRetries) }, retryDelay())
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
    let videoRetries = 0
    video.addEventListener("error", () => {
      if (++videoRetries <= MAX_RETRIES) {
        this.videoTimer = setTimeout(() => { video.src = retryUrl(this.srcValue, videoRetries) }, retryDelay())
        return
      }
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
