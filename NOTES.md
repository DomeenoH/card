# Domino 个人主页重建验收

**measured · T5 完成，仍有一处显示缺陷。** WebKit 在禁用 JavaScript 且两张图片都返回 404 时，会在封面和头像中央显示破图图标，遮住头像的「多」。同一页面的 7 个静态链接仍可用。复现方法见下文，修复列为 T6。

## 重建前后

- **measured** · 对照 `aeacd10` 和 `f64e9b5`，`git diff --stat aeacd10 f64e9b5` 只列出 `index.html`。源文件从 33,233 字节减至 14,796 字节。标题、姓名、工作室、简介、法语引文、兴趣和导航文字保留。7 个静态链接指向 6 个地址，顺序和打开方式不变。两张图、Atom 和两个代理的地址不变。
- **measured** · `1fd4b7a` 将资料和最近更新放进同一页的自然滚动区域，去掉远程字体、图标脚本、自绘光标和离线样例文章。窄屏先展示资料，宽屏左右分栏。博客首页入口始终可见。
- **measured** · `f64e9b5` 增加空列表提示和失败重试，读取文章无需等待图片加载。混合输入按原顺序保留前 10 篇有效文章，缺失日期和摘要时省略相应内容。

## 本地验收记录

**measured** · 本地 HTTP 入口与 `git show f64e9b5:index.html` 逐字节一致。Playwright CLI 0.1.27 驱动 Chrome 159 和 WebKit 27.2。路由拦截所有外部请求，用本地图片、模拟订阅和回环延迟服务测试。下表每行均为本轮实测，次数按每个引擎分别统计。

| 检查 | 预期 | measured · 结果 |
| --- | --- | --- |
| 静态检查 | 标记有效，内联脚本通过语法和类型检查 | 通过。`tidy -qe`、`node --check`、TypeScript 5.9.3 的 `--strict --allowJs --checkJs --noEmit --target es2020 --lib es2022,dom` 和 `git diff --check aeacd10 f64e9b5` 均退出 0 |
| 布局 | 长标题完整换行，页面无横溢或嵌套滚动 | 通过。320、390、768、959、960、1024、1440 px 各测常规、根字号 200%、缺图、禁脚本、禁脚本且缺图、减弱动态，共 42 组。959 px 单栏，960 px 双栏。Chrome 另测 7 档页面缩放至 2 倍 |
| 导航与焦点 | 顺序符合阅读顺序，控件可见可点 | 通过。287 次键盘移焦均有 3 px 轮廓，126 次模拟触控命中。Chrome 用 Tab，当前 macOS WebKit 用 Option+Tab。独立链接最小边长 44 px。正文、次要文字、链接及焦点色对纸色背景的最低对比度为 6.31∶1 |
| 打开链接 | 目标地址和新窗口行为正确 | 通过。逐项按 Enter，禁脚本时 5 个同页、2 个新页。加载一篇测试文章时多 1 个新页。新页的 opener 均为空，目标由本地测试响应接管 |
| 图片 | 图片正常显示，禁用动态时隐藏 GIF，缺图时保留干净的占位 | **部分失败**。两引擎都读到 640×509 封面和 208×198 头像。减弱动态时头像中央与静态占位一致。WebKit 禁脚本且缺图时出现下述差异 |
| 文章 | 空列表有提示，坏项跳过，主源失败换源，双源失败可重试 | 通过。60 项解析断言和 13 组请求结果通过，包括网络、HTTP、JSON、格式、状态和全坏数据。两张图片仍挂起时文章已完成处理。日期保留来源日，支持 Intl.Segmenter 时超过 60 个字素才截断 |
| 重试 | 连按不会重复请求，恢复后焦点合理 | 通过。Enter、空格、主动移焦、模拟触摸均走完首轮失败、重试失败、再次恢复。键盘焦点按结果落到首篇或博客首页，主动移走后不抢回 |
| 超时 | 响应体和响应头卡住时都能退出加载 | 通过。主源卡在响应体，备用卡在响应头，Chrome 共 6,022 ms，WebKit 共 6,010 ms。两者都清除忙状态并显示重试。禁用 Intl.Segmenter 后，备用成功时摘要末尾保留完整 🌱… |

## T6 复现和通过条件

**measured** · 在 320×640 视口下，两张图均返回 404，分别启用和禁用脚本。比较顶部 190 px，Chrome 图像一致，WebKit 不一致。用 Pillow 比较 WebKit 截图，封面和头像中央各取 16×16 px，分别有 240 和 256 个像素变化。下方 y=190 至 439 的资料区域没有像素变化。

**inferred** · 禁用脚本后 `onerror` 无法隐藏失败的图片。现有 `img::before` 在该 WebKit 版本没有遮住浏览器绘制的破图标记。修复后两引擎都应显示干净的封面占位和「多」，同时保留正常图片、减弱动态行为与 7 个静态入口。

在仓库根目录运行以下命令，服务仅公开当前入口。另开终端，在打印出的临时目录中分别用 Chrome 和 WebKit 的 Playwright CLI 空白会话执行 `playwright-cli --raw run-code --filename=compare.js`。两个引擎均返回 `sameTop: true` 且占位清晰才通过。

```sh
D=$(mktemp -d)
mkdir "$D/site"
ln -s "$PWD/index.html" "$D/site/index.html"
awk '/^```js$/{copy=1;next} /^```$/{copy=0} copy' NOTES.md > "$D/compare.js"
printf '%s\n' "$D"
python3 -m http.server 59214 --bind 127.0.0.1 --directory "$D/site"
```

```js
async page => {
  const home = 'http://127.0.0.1:59214/'
  const browser = page.context().browser()
  const shots = []
  for (const javaScriptEnabled of [true, false]) {
    const ctx = await browser.newContext({javaScriptEnabled, viewport:{width:320,height:640}})
    try {
      await ctx.route('**/*', r => r.request().url() === home
        ? r.continue() : r.fulfill({status:404,body:''}))
      const p = await ctx.newPage()
      p.setDefaultTimeout(3000)
      await p.goto(home)
      if (await p.locator('a').count() !== 7) throw Error('static links')
      shots.push(await p.screenshot({clip:{x:0,y:0,width:320,height:190}}))
    } finally { await ctx.close() }
  }
  return {browser:browser.browserType().name(), sameTop:shots[0].equals(shots[1])}
}
```

**measured · 范围** · 本轮没有访问线上订阅、外链终点或生产数据。未测真实设备、读屏软件、Firefox 或 Safari 应用。上述 WebKit 结果限于本机 Playwright 构建。
