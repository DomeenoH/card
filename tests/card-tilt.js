// Run with playwright-cli --raw run-code --filename=tests/card-tilt.js
async page => {
  const home = 'http://127.0.0.1:59214/'
  const browser = page.context().browser()
  const engine = browser.browserType().name()
  const viewport = { width: 1440, height: 900 }
  const post = { title: '关于十二月的几张照片', link: 'https://example.org/1' }

  async function checkCard(options, test) {
    const context = await browser.newContext({ viewport, ...options })
    try {
      await context.route('**/*', route => {
        const req = route.request()
        if (req.url() === home) return route.continue()
        if (req.resourceType() === 'fetch') {
          return route.fulfill({ json: { status: 'ok', items: [post] } })
        }
        return route.abort()
      })
      const p = await context.newPage()
      p.setDefaultTimeout(2500)
      await p.goto(home)
      const card = p.getByRole('main')
      await card.getByRole('link', { name: post.title }).waitFor()
      // Let resize and media-query notifications finish before moving the pointer.
      const settle = () => p.evaluate(() => new Promise(resolve => {
        requestAnimationFrame(() => requestAnimationFrame(resolve))
      }))
      const check = async (direction, label) => {
        const state = await card.evaluate(async el => {
          await Promise.all(el.getAnimations().map(animation => animation.finished))
          const { transform, boxShadow } = getComputedStyle(el)
          const matrix = new DOMMatrix(transform === 'none' ? undefined : transform)
          const rect = el.getBoundingClientRect()
          return {
            depth: getComputedStyle(el.parentElement).perspective,
            shadow: boxShadow !== 'none', flat: matrix.isIdentity,
            x: matrix.m32, y: matrix.m13,
            inside: rect.top >= 0 && rect.left >= 0 && rect.right <= innerWidth &&
              document.documentElement.scrollWidth <= innerWidth
          }
        })
        const rotated = direction * state.x < 0 && direction * state.y < 0 && state.depth === '1000px'
        if (!state.inside || !state.shadow || !(direction ? rotated : state.flat)) {
          throw Error(label + ' ' + JSON.stringify(state))
        }
      }
      await settle()
      await test(p, check, settle)
    } finally {
      await context.close()
    }
  }

  await checkCard({}, async (p, check, settle) => {
    await p.mouse.move(1260, 120)
    await check(1, 'top right')
    await p.mouse.move(180, 780)
    await check(-1, 'bottom left')
    const blog = p.getByRole('link', { name: '博客首页' })
    const box = await blog.boundingBox()
    const x = box.x + box.width / 2, y = box.y + box.height / 2
    await p.mouse.move(x, y)
    await check(-1, 'hold over link')
    if (!await blog.evaluate((el, point) => el === document.elementFromPoint(...point), [x, y])) {
      throw Error('Blog link moved away from the pointer')
    }
    await p.evaluate(() => document.dispatchEvent(new PointerEvent('pointerleave')))
    await check(0, 'leave')
    await p.mouse.move(1320, 60)
    await p.keyboard.press(engine === 'webkit' ? 'Alt+Tab' : 'Tab')
    await check(0, 'keyboard')
    await p.setViewportSize({ width: 1023, height: 768 })
    await settle()
    await p.mouse.move(50, 50)
    await check(0, 'narrow')
    await p.setViewportSize({ width: 1024, height: 768 })
    await settle()
    await p.mouse.move(1020, 5)
    await check(1, 'desktop breakpoint')
    // Simulate a long feed arriving while the smaller loading card is tilted.
    const card = p.getByRole('main')
    await card.evaluate(el => { el.style.minHeight = '2000px' })
    await settle()
    if (await card.evaluate(el => el.getAnimations().length)) throw Error('Still tilting at the old size')
    await check(0, 'feed resized')
    await p.mouse.move(3, 760)
    await check(-1, 'long feed')
    await p.emulateMedia({ reducedMotion: 'reduce' })
    await settle()
    await p.mouse.move(5, 750)
    await check(0, 'reduced motion')
  })
  await checkCard({ hasTouch: true }, async (p, check) => {
    await p.touchscreen.tap(1200, 100)
    await p.mouse.move(1250, 110)
    await check(0, 'touch')
  })
  return { engine, tilt: 'pass', reset: 'pass', reducedMotion: 'pass', touch: 'pass' }
}
