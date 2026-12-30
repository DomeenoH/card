// Run with playwright-cli --raw run-code --filename=tests/feed-accessibility.js
async page => {
  const home = 'http://127.0.0.1:59214/'
  const browser = page.context().browser()
  const engine = browser.browserType().name()
  const context = await browser.newContext({ viewport: { width: 320, height: 640 }, reducedMotion: 'reduce' })
  const failures = []
  const check = (ok, message) => { if (!ok) failures.push(message) }
  const ok = items => ({ json: { status: 'ok', items } })
  const offline = { status: 503, body: '' }
  const blank = { title: ' \u200b\u200c\u200d ', link: 'https://example.org/blank' }
  const first = {
    title: '👩‍💻 开发手记', link: 'https://example.org/1', pubDate: '2026-12-30',
    description: '&#8203;&nbsp;', content: '<p>正文摘要</p>'
  }
  const long = { title: 'W'.repeat(1200), link: 'https://example.org/2' }
  const next = { title: '长标题'.repeat(300), link: 'https://example.org/3' }
  const last = { title: '下一篇', link: 'https://example.org/4' }
  let replies = [ok([]), offline, offline, ok([blank]), ok([first])]
  try {
    await context.route('**/*', route => {
      const request = route.request()
      if (request.url() === home) return route.continue()
      if (request.resourceType() === 'fetch') return route.fulfill(replies.shift() || offline)
      check(!request.url().endsWith('.gif'), 'Animated avatar requested with reduced motion')
      return route.abort()
    })
    const p = await context.newPage()
    p.setDefaultTimeout(3000)
    const updates = p.getByRole('region', { name: '最近更新' })
    const status = updates.getByRole('status')
    const lists = updates.getByRole('list')
    const retry = updates.getByRole('button', { name: '重试' })
    const focused = locator => locator.evaluate(el => el === document.activeElement)
    const tab = engine === 'webkit' ? 'Alt+Tab' : 'Tab'

    await p.goto(home)
    await status.filter({ hasText: '暂时没有文章' }).waitFor()
    check(!await lists.count() && !await retry.count(), 'Empty feed exposes an empty list or retry')
    await p.reload()
    await retry.waitFor()
    check(await status.textContent() === '暂时无法读取文章', 'Missing failure message')
    check(!await lists.count(), 'Failed feed exposes an empty list')
    for (let i = 0; i < 8; i++) await p.keyboard.press(tab)
    check(await focused(retry), 'Retry unreachable after the seven static links')
    await p.keyboard.press('Enter')
    await retry.waitFor({ state: 'hidden' })
    const articles = lists.getByRole('link')
    check(await focused(articles.first()), 'Retry lost focus')
    check(await articles.first().getAttribute('href') === first.link, 'Invisible title prevented fallback')
    check(await status.textContent() === '已加载 1 篇文章', 'Missing recovery announcement')
    check(!replies.length, 'Backup feed was never requested')

    // Also exercise a successful load without moving focus to the feed.
    replies = [ok([blank, first, long, next, last])]
    await p.reload()
    await articles.first().waitFor()
    check(await articles.count() === 4, 'Invisible title created a keyboard stop')
    check(await status.textContent() === '已加载 4 篇文章', 'Incorrect accessible result count')
    check(await lists.getByRole('link', { name: first.title, exact: true }).count() === 1, 'Verbose link name')
    check(await lists.getByText('正文摘要', { exact: true }).count() === 1, 'Invisible description hid the summary')
    check(await lists.getByText('2026/12/30').isVisible(), 'Missing date')
    const headings = await lists.getByRole('heading', { level: 3 }).allTextContents()
    check(headings.includes(long.title) && headings.includes(next.title), 'Title truncated')
    for (let i = 0; i < 7; i++) await p.keyboard.press(tab)
    for (const [i, post] of [first, long, next, last, next, long, first].entries()) {
      await p.keyboard.press(i < 4 ? tab : 'Shift+' + tab)
      const visible = await p.evaluate(async href => {
        await new Promise(resolve => requestAnimationFrame(resolve))
        const link = document.activeElement
        const rect = link.getBoundingClientRect()
        const style = getComputedStyle(link)
        const edge = parseFloat(style.outlineWidth) + parseFloat(style.outlineOffset)
        return link.href === href && link.matches('a:focus-visible') && edge > 0 &&
          rect.top >= edge - 1 && rect.top < innerHeight &&
          (rect.height + 2 * edge > innerHeight || rect.bottom <= innerHeight - edge + 1)
      }, post.link)
      check(visible, 'Incorrect or clipped focus at step ' + (i + 1))
    }
    await p.evaluate(() => { document.documentElement.style.fontSize = '200%' })
    check(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'Horizontal overflow')
    if (failures.length) throw Error(failures.join(' / '))
    return { engine, empty: 'pass', recovery: 'pass', articles: 'pass', keyboard: 'pass' }
  } finally {
    await context.close()
  }
}
