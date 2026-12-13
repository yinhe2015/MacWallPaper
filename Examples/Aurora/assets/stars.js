const canvas = document.querySelector('canvas')
const ctx = canvas.getContext('2d', { alpha: false })
// Keep the light field small and reuse its pixels. The visible canvas always
// receives a complete opaque sky, with no clear between animation frames.
const sky = document.createElement('canvas')
const w = sky.width = 640
const h = sky.height = 360
const light = sky.getContext('2d', { alpha: false })
const frame = light.createImageData(w, h)
const pixels = frame.data
const night = light.createLinearGradient(0, 0, 0, h)
night.addColorStop(0, '#040a20')
night.addColorStop(.42, '#0a2142')
night.addColorStop(.69, '#215073')
night.addColorStop(.84, '#6889a8')
light.fillStyle = night
light.fillRect(0, 0, w, h)
const background = light.getImageData(0, 0, w, h).data
const stars = Array.from({length: 440}, () => ({
  x: Math.random(), y: Math.random() * .81, r: .3 + Math.random() ** 4 * 1.2
}))

// Travel through saturated hues instead of blending complementary RGB colors.
const { sin, cos, PI } = Math
function nextHue(current) {
  let hue
  do { hue = 136 + Math.random() * 174 } while (Math.abs(hue - current) < 42)
  return hue
}
let from = nextHue(0)
let to = nextHue(from)
let phase = 0
function color(hue) {
  return [0, 120, 240].map(offset => 14 + 123 * Math.max(0, Math.min(1,
    Math.abs(((hue - offset + 540) % 360) - 180) / -60 + 2)))
}

// The lower hem is narrow and the light above it fades out in long rays.
const glow = Float32Array.from({length: 512}, (_, i) => {
  const dy = i - 368
  return .73 * Math.exp(-Math.abs(dy) / (dy < 0 ? 55 : 9)) + .27 * Math.exp(-(dy * dy) / 4700)
})
function ribbon(t, hue, layer) {
  const [red, green, blue] = color(hue)
  const drift = .105 * sin(.16 * t + layer * 2)
  for (let x = 0; x < w; x++) {
    const u = x / w
    const v = u + drift
    const fold = 7 * v + .44 * sin(.24 * t + 11 * v) + layer * 2.4
    const arc = .57 - .17 * layer - .97 * (v - .42) ** 2
    const hem = Math.round(h * (arc + .075 * sin(fold) + .023 * sin(2.1 * fold - t * .15)))
    const rays = .91 + .055 * sin(83 * fold + t) + .035 * sin(127 * v - .38 * t)
    const strength = rays * (layer ? .64 : 1) * (.8 + .2 * cos(1.8 * fold + t * .21))
    const end = Math.min(h, hem + glow.length - 368)
    for (let y = 0, p = x * 4; y < end; y++, p += w * 4) {
      const amount = strength * glow[y - hem + 368]
      pixels[p] += red * amount
      pixels[p + 1] += green * amount
      pixels[p + 2] += blue * amount
    }
  }
}

function paint(t) {
  const hue = from + (to - from) * (.5 - .5 * cos(PI * phase))
  pixels.set(background)
  ribbon(t, hue + 65, 1)
  ribbon(t, hue, 0)
  light.putImageData(frame, 0, 0)
  ctx.globalAlpha = 1
  ctx.drawImage(sky, 0, 0, canvas.width, canvas.height)
  ctx.fillStyle = '#e7ffff'
  for (const s of stars) {
    ctx.globalAlpha = .55 + .34 * sin(t + s.x * 173)
    ctx.beginPath()
    ctx.arc(((s.x + t / 450) % 1) * canvas.width, s.y * canvas.height,
      s.r * canvas.width / 1600, 0, 2 * PI)
    ctx.fill()
  }
}
let elapsed = 0
function resize() {
  const scale = Math.min(devicePixelRatio, 1920 / Math.max(innerWidth, innerHeight, 1))
  canvas.width = Math.max(1, Math.round(innerWidth * scale))
  canvas.height = Math.max(1, Math.round(innerHeight * scale))
  paint(elapsed)
}
resize()
addEventListener('resize', resize)
let last = performance.now()
function draw(now) {
  requestAnimationFrame(draw)
  if (now - last < 1000 / 30 - 1) return
  const dt = Math.min(.1, (now - last) / 1000)
  last = now
  elapsed += dt
  phase += dt / 20
  if (phase >= 1) {
    from = to
    to = nextHue(from)
    phase -= 1
  }
  paint(elapsed)
}
requestAnimationFrame(draw)
