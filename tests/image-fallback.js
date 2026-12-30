// Run with playwright-cli --raw run-code --filename=tests/image-fallback.js
async page => {
  const home = 'http://127.0.0.1:59214/'
  const browser = page.context().browser()

  async function capture({ javaScriptEnabled = false, reducedMotion = 'no-preference', cover, avatar } = {}) {
    const context = await browser.newContext({
      javaScriptEnabled, reducedMotion, viewport: { width: 320, height: 640 }
    })
    try {
      await context.route('**/*', route => {
        const request = route.request()
        if (request.url() === home) return route.continue()
        const fill = request.url().endsWith('.gif') ? avatar : cover
        if (request.resourceType() !== 'image' || !fill) return route.fulfill({ status: 404, body: '' })
        return route.fulfill({
          contentType: 'image/svg+xml',
          body: `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64"><rect width="64" height="64" fill="${fill}"/></svg>`
        })
      })
      const p = await context.newPage()
      await p.goto(home)
      if (await p.getByRole('link').count() !== 7) throw Error('Expected seven static links')
      if (!avatar && !await p.getByText('多', { exact: true }).isVisible()) throw Error('Missing avatar initial')
      if (avatar && reducedMotion === 'no-preference' && !await p.getByRole('img', { name: 'Domino', exact: true }).isVisible()) {
        throw Error('Missing avatar name')
      }
      return await p.screenshot({ clip: { x: 0, y: 0, width: 320, height: 190 } })
    } finally {
      await context.close()
    }
  }

  const missing = await capture()
  const sameTop = missing.equals(await capture({ javaScriptEnabled: true }))
  if (!sameTop) throw Error('404 rendering changes when JavaScript is disabled')
  // A transparent image exposes the placeholder without any native error UI.
  if (!missing.equals(await capture({ cover: 'none', avatar: 'none' }))) throw Error('404 obscures the placeholder')

  const cover = 'orange', avatar = 'blue'
  const both = await capture({ cover, avatar })
  const coverOnly = await capture({ cover })
  const avatarOnly = await capture({ avatar })
  if (missing.equals(coverOnly) || both.equals(avatarOnly)) throw Error('Cover did not render')
  if (missing.equals(avatarOnly) || both.equals(coverOnly)) throw Error('Avatar did not render')
  const reduced = await capture({ cover, avatar, reducedMotion: 'reduce' })
  if (!reduced.equals(coverOnly)) throw Error('Reduced motion should show the cover and static avatar')
  return { browser: browser.browserType().name(), sameTop, images: 'pass', reducedMotion: 'pass' }
}
