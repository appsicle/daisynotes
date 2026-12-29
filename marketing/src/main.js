import { drawFrame } from './sequence.js'

const film = document.querySelector('#film')
if (film) {
  const canvas = film.querySelector('canvas')
  const ctx = canvas.getContext('2d', { alpha: false })
  const audio = film.querySelector('audio')
  const photo = film.querySelector('img')
  const play = film.querySelector('.play')
  const seek = film.querySelector('input')
  const mute = film.querySelector('.mute')
  const portrait = matchMedia('(max-aspect-ratio: 4/5)')
  const calm = matchMedia('(prefers-reduced-motion: reduce)')
  let frame, ready = false

  function paint() {
    if (!film.open || !ready) return
    const t = audio.currentTime
    drawFrame(ctx, t, photo, portrait.matches, calm.matches)
    seek.value = t
    seek.style.setProperty('--position', (t / Number(seek.max) * 100) + '%')
    const action = audio.ended ? 'Replay' : audio.paused ? 'Play' : 'Pause'
    if (play.textContent !== action) play.textContent = action
  }

  function resize() {
    if (!film.open) return
    const w = portrait.matches ? 740 : 1440
    const h = portrait.matches ? 1220 : 810
    const ratio = Math.min(3, Math.max(1, canvas.clientWidth * devicePixelRatio / w))
    canvas.width = Math.round(w * ratio)
    canvas.height = Math.round(h * ratio)
    paint()
  }

  function tick() {
    cancelAnimationFrame(frame)
    paint()
    if (film.open && !audio.paused) frame = requestAnimationFrame(tick)
  }

  async function start() {
    if (audio.ended) audio.currentTime = 0
    try {
      await audio.play()
    } catch {
      if (film.open && audio.error) film.querySelector('.fallback').hidden = false
    }
    tick()
  }

  function toggle() {
    if (audio.paused) start()
    else audio.pause()
  }

  // Pages serves the whole track even for range requests. A local blob lets
  // browsers seek precisely instead of jumping back to the start.
  async function prepareTrack() {
    if (!/^https?:/.test(audio.src)) return
    try {
      const response = await fetch(audio.src)
      if (response.ok) audio.src = URL.createObjectURL(await response.blob())
    } catch {
      // Leave the original URL available for direct playback.
    }
  }

  const assets = Promise.all([
    prepareTrack(),
    photo.decode(),
    document.fonts.load('600 57px Literata'),
    document.fonts.load('31px Literata'),
    document.fonts.load('23px Modernist'),
  ]).then(() => { ready = true; paint() }).catch(() => {
    film.querySelector('.fallback').hidden = false
  })

  document.querySelector('.watch').addEventListener('click', () => {
    film.showModal()
    audio.currentTime = 0
    resize()
    if (ready) start()
    else assets.then(() => { if (ready && film.open) start() })
  })
  play.addEventListener('click', toggle)
  canvas.addEventListener('click', toggle)
  seek.addEventListener('input', () => { audio.currentTime = Number(seek.value); paint() })
  mute.addEventListener('click', () => {
    audio.muted = !audio.muted
    mute.textContent = audio.muted ? 'Unmute' : 'Mute'
  })
  for (const event of ['play', 'pause', 'ended', 'seeked']) audio.addEventListener(event, tick)
  window.addEventListener('resize', resize)
  document.addEventListener('visibilitychange', () => { if (document.hidden) audio.pause() })
  film.querySelector('.close').addEventListener('click', () => film.close())
  film.addEventListener('click', event => { if (event.target === film) film.close() })
  film.addEventListener('close', () => { audio.pause(); cancelAnimationFrame(frame) })
}
