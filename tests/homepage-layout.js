// Run with playwright-cli --raw run-code --filename=tests/homepage-layout.js
async page => {
  const home = 'http://127.0.0.1:59214/'
  const browser = page.context().browser()
  const context = await browser.newContext({ reducedMotion: 'reduce' })
  const first = {
    link: 'https://example.org/1', title: '关于十二月的几张照片', pubDate: '2026-12-28',
    description: '整理相机里的照片时，发现这个月拍得最多的竟然是窗台。'
  }
  const second = { link: 'https://example.org/2', title: '没有日期的文章' }
  let items = [first, second]
  try {
    await context.route('**/*', route => {
      const request = route.request()
      if (request.url() === home) return route.continue()
      if (request.resourceType() === 'fetch') return route.fulfill({ json: { status: 'ok', items } })
      return route.abort()
    })
    const p = await context.newPage()
    p.setDefaultTimeout(3000)
    await p.goto(home)
    const feed = p.getByRole('region', { name: '最近更新' })
    const titles = feed.getByRole('heading', { level: 3 })
    await titles.nth(1).waitFor()
    const results = []
    for (const [width, height] of [[320, 640], [390, 844], [960, 640], [1440, 900]]) {
      await p.setViewportSize({ width, height })
      const links = await p.getByRole('navigation').getByRole('link').evaluateAll(
        nodes => nodes.map(node => node.getBoundingClientRect())
      )
      if (links.length !== 4 || links.some(r => r.height < 44 || r.width < 44 || r.y !== links[0].y)) {
        throw Error('Navigation does not fit one accessible row at ' + width)
      }
      const date = await feed.getByText('2026/12/28').boundingBox()
      const title = await titles.first().boundingBox()
      const next = await titles.nth(1).boundingBox()
      const summary = await feed.getByText(first.description).boundingBox()
      if (summary.y + summary.height > height) throw Error('First summary below the fold at ' + width)
      if (title.x !== next.x || title.x !== summary.x) throw Error('Misaligned articles at ' + width)
      if (width >= 960 && (date.x + date.width > title.x || date.y >= title.y + title.height)) {
        throw Error('Date does not sit beside the title at ' + width)
      }
      results.push([width, Math.round(summary.y + summary.height)])
      await p.evaluate(() => { document.documentElement.style.fontSize = '200%' })
      if (await p.evaluate(() => document.documentElement.scrollWidth > innerWidth)) {
        throw Error('Horizontal overflow at 200% at ' + width)
      }
      await p.evaluate(() => { document.documentElement.style.fontSize = '' })
    }
    items = [second]
    await p.reload()
    await titles.first().waitFor()
    if ((await titles.first().boundingBox()).x !== (await feed.boundingBox()).x) {
      throw Error('Empty date column when no posts have dates')
    }
    return { engine: browser.browserType().name(), summaryBottom: results, undated: 'pass' }
  } finally {
    await context.close()
  }
}
