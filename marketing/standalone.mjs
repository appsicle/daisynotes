// Local previews must work in viewers that can't read adjacent files.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs'
import { extname } from 'node:path'

const types = {
  '.woff': 'font/woff', '.otf': 'font/otf', '.jpg': 'image/jpeg',
  '.png': 'image/png', '.m4a': 'audio/mp4',
}
function embed(file, base) {
  const path = new URL(file, base)
  const mime = types[extname(path.pathname)]
  if (!mime) throw new Error('Unknown asset ' + file)
  return 'data:' + mime + ';base64,' + readFileSync(path).toString('base64')
}

const output = new URL('../dist/', import.meta.url)
mkdirSync(output, {recursive: true})
for (const [source, name] of [['index', 'landing'], ['open-source', 'details']]) {
  const page = new URL('./dist/' + source + '.html', import.meta.url)
  const built = readFileSync(page, 'utf8')
    .replace(/<script type="module"[^>]*src="([^"]+)"[^>]*><\/script>/g,
      (_, src) => '<script type="module">' + readFileSync(new URL(src, page), 'utf8') + '</script>')
    .replace(/<link rel="stylesheet" crossorigin /g, '<link rel="stylesheet" ')
  writeFileSync(page, built)
  const html = built
    .replace(/<link rel="stylesheet"[^>]*href="([^"]+)"[^>]*>/g, (_, href) => {
      const file = new URL(href, page)
      const css = readFileSync(file, 'utf8').replace(/url\(["']?(\.\/[^"')]+)["']?\)/g,
        (_, url) => 'url(' + embed(url, file) + ')')
      return '<style>' + css + '</style>'
    })
    .replace(/<meta property="og:image"[^>]*>/g, '')
    .replace(/href="(\.\/assets\/[^"]+\.png)"/g, (_, src) => 'href="' + embed(src, page) + '"')
    .replace(/src="([^"]+\.(?:m4a|jpg)[^"]*)"/g, (_, src) => 'src="' + embed(src, page) + '"')
    .replaceAll('./open-source.html', './daisy-details.html')
    .replaceAll('./index.html', './daisy-landing.html')
  if (/file:\/\/|\.\/assets\/|<link rel="stylesheet"/.test(html)) throw new Error('External asset in ' + name)
  writeFileSync(new URL('daisy-' + name + '.html', output), html)
}
writeFileSync(new URL('daisy-notes.mp4', output), readFileSync(new URL('./dist/daisy-notes.mp4', import.meta.url)))
