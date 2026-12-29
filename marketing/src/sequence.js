// One clock for the in-page player and video export. All positions are fixed
// before playback. Only the text prefix and the two result entrances change.
const lines = [
  ['I tried making Grandma’s scallion', .3, 3.17],
  ['pancakes this morning. Mine came out', 3.24, 6.52],
  ['like coasters.', 6.6, 7.93],
  ['Hers had layers you could peel apart.', 8.58, 11.83],
  ['I’d forgotten about that little bowl', 13.16, 16.24],
  ['of flour and oil.', 16.32, 17.77],
].map(([text, start, end]) => {
  const times = [0]
  for (const ch of text) {
    const weight = ch === ' ' ? 1.5 : ch === ',' ? 3 : 1 + .21 * Math.sin(times.length * 1.7)
    times.push(times.at(-1) + weight)
  }
  return { text, start, end, times: times.map(n => start + (end - start) * n / times.at(-1)) }
})

const clamp = x => Math.max(0, Math.min(1, x))
const ink = '#27241f'
const secondary = '#746f68'
const moss = '#427253'
const gold = '#ffb611'

export function drawFrame(c, t, photo, mobile = false, calm = false) {
  const w = mobile ? 740 : 1440
  const h = mobile ? 1220 : 810
  const scale = c.canvas.width / w
  c.save()
  c.scale(scale, scale)
  c.fillStyle = '#fbf9f5'
  c.fillRect(0, 0, w, h)
  function type(text, x, y, font, color = ink) {
    c.font = font
    c.fillStyle = color
    c.fillText(text, x, y)
  }
  function stroke(x1, y1, x2, y2, color = '#dedbd5') {
    c.strokeStyle = color
    c.lineWidth = 1
    c.beginPath()
    c.moveTo(x1, y1)
    c.lineTo(x2, y2)
    c.stroke()
  }
  const left = mobile ? 42 : 77
  const top = mobile ? 65 : 176
  type('Sunday, June 14', left, top, '600 44px Literata')
  for (const [i, line] of lines.entries()) {
    if (i && t < line.start) break
    const n = line.times.filter(at => at <= t).length - 1
    const text = line.text.slice(0, Math.max(0, n))
    const y = top + (mobile ? 62 : 90) + i * (mobile ? 44 : 56) + (i >= 3 ? 23 : 0)
    type(text, left, y, '31px Literata')
    if (t < (lines[i + 1]?.start ?? 18.06)) {
      c.fillStyle = '#2688e7'
      c.fillRect(left + c.measureText(text).width + 3, y - 29, 2.6, 38)
    }
  }

  const x = mobile ? 0 : 824
  const y = mobile ? 404 : 0
  c.fillStyle = '#f3f1ed'
  c.fillRect(x, y, w - x, h - y)
  if (mobile) stroke(0, y, w, y)
  else stroke(x, 0, x, h)
  c.translate(x + (mobile ? 47 : 45), y)
  const width = w - x - (mobile ? 94 : 90)
  const arrive = [4.24, 10.55]
  const progress = arrive.map(start => clamp((t - start) / .7))
  const bloom = progress[0] + progress[1]
  c.save()
  c.translate(22, 64)
  c.rotate(calm ? 0 : bloom * Math.PI / 6)
  for (let i = 0; i < 12; i++) {
    c.rotate(Math.PI / 6)
    const p = clamp(bloom * 7 - i)
    c.fillStyle = p ? '#fff' : '#e6e2da'
    c.beginPath()
    c.roundRect(-3.9, -19 - 5*p, 7.8, 15 + 5*p, 4)
    c.fill()
  }
  c.fillStyle = gold
  c.beginPath()
  c.arc(0, 0, 8.6, 0, 2*Math.PI)
  c.fill()
  c.restore()
  type('Discoveries', 62, 73, '28px Modernist')
  stroke(0, 118, width, 118)

  function result(i, paint) {
    const p = progress[i]
    if (p === 0) return
    c.save()
    c.globalAlpha = calm ? 1 : clamp(p * 1.65)
    c.translate(0, calm ? 0 : 28 * (1 - p) ** 4)
    paint()
    c.restore()
  }
  result(0, () => {
    type('thewoksoflife.com', 0, 169, '22px Modernist', moss)
    type('Scallion pancakes', 0, 222, '600 30px Literata')
    type('Roll the dough around the scallions, coil', 0, 268, '23px Modernist', secondary)
    type('it into a spiral, then flatten it again.', 0, 300, '23px Modernist', secondary)
    stroke(0, 345, width, 345)
  })
  result(1, () => {
    c.save()
    c.beginPath()
    c.roundRect(0, 381, width, 182, 16)
    c.clip()
    // https://omnivorescookbook.com/chinese-scallion-pancakes/
    const height = photo.width * 182 / width
    c.drawImage(photo, 0, photo.height * .54 - height/2, photo.width, height, 0, 381, width, 182)
    c.restore()
    type('omnivorescookbook.com', 0, 613, '22px Modernist', moss)
    type('The trick to flaky layers', 0, 664, '600 30px Literata')
    type('Mix flour and oil into a paste. Spread it', 0, 710, '23px Modernist', secondary)
    type('over the dough to keep the layers apart.', 0, 742, '23px Modernist', secondary)
  })
  c.restore()
}
