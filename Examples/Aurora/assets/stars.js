const canvas = document.querySelector('canvas')
const ctx = canvas.getContext('2d')
const stars = Array.from({length: 420}, () => ({
  x: Math.random(), y: Math.random() * .84, r: .25 + Math.random() ** 4 * 1.1
}))
function resize() {
  canvas.width = innerWidth
  canvas.height = innerHeight
}
resize()
addEventListener('resize', resize)
let last = -100
function draw(t) {
  requestAnimationFrame(draw)
  if (t - last < 32) return
  last = t
  ctx.clearRect(0, 0, canvas.width, canvas.height)
  ctx.fillStyle = '#e7ffff'
  for (const s of stars) {
    ctx.globalAlpha = .54 + .36 * Math.sin(t / 1030 + s.x * 173)
    ctx.beginPath()
    ctx.arc(((s.x + t / 450000) % 1) * canvas.width, s.y * canvas.height, s.r, 0, Math.PI * 2)
    ctx.fill()
  }
}
requestAnimationFrame(draw)
