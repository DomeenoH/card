目标（measured，TASKS.md T9）：Domino 要在新版主页恢复 master 的 3D 卡片风格，并在本地验证、截图。
最小改动（measured，git show --stat 156fadb）：复用 body 和 main 做透视容器与卡片，修改 index.html 的样式及鼠标交互，新增 tests/card-tilt.js。资料、链接、订阅逻辑保留。
# STATE · T9 完成（measured）
## 工作清单（playbooks/feature.md 原文）
1. 先定数据形状：核心类型/表结构/接口签名写进 STATE.md，再写逻辑。
2. 拆可验证的小块：每块结束都有一个能跑的检查，逐块验证再进下一块。
3. 先删后加：要替换旧路径，先迁调用方、删旧的，再加新的，不留兼容层。
4. 验证：类型检查 + 相关测试 + 真实入口走一遍（页面/命令），
   贴命令和结果（measured）。编译过不算验证。
5. 边界：校验放系统边界，内部信任类型；非法状态用类型挡住。

## 当前状态
- measured：`git show --stat -1` 为 feat/rebuild-20261231 本地提交 156fadb，基线 ad8376f。仅提交上述两个文件。记录、截图未跟踪。未合并、推送、部署或访问生产数据。
- measured：`git show master:index.html`（aeacd10）与 `git diff ad8376f 156fadb -- index.html` 对照，恢复 1000px 透视、960px 桌面卡片、24px 圆角、分层投影、preserve-3d、0.4s 原缓动及指针偏移除以 60 的双轴旋转。背景复用现有封面，保留新版自然滚动和 960px 分栏断点。
- measured：tiltCard(event: PointerEvent): void 只在 ≥1024px、可悬停、精细指针且允许动态时处理鼠标，水平与垂直角度上限分别 8° 和 5°，卡片超 800px 后减小角度。在链接或按钮上保持位置。resetCard(): void 清除 transform，绑定离开、失焦、键盘、视口和媒体条件变化，ResizeObserver 在卡片变高时取消旧角度的过渡。无新依赖、表或数据接口。
- measured：`python3 check.py` 在临时目录 T 对照 ad8376f，body 开头到 fetchBlog() 调用逐字节不变，全部 URL 及顺序相同，7 个静态入口保留。

## 验收与排查
- measured：临时目录 T=/tmp/domino-t9.A2FDKv6j，ROOT 为仓库根。按 NOTES.md 仅在 127.0.0.1:59214 提供 index.html，curl 与文件 cmp 一致。Playwright CLI 0.1.27 使用 Chrome 159、WebKit 27.2。默认 WebKit 2412 不存在，改用 T/wk.json 指向已装的 2388。拦截外部请求，本地图片与模拟订阅，不访问外链终点。
- measured：`bash both.sh baseline "$ROOT/tests/card-tilt.js"` 的初版用例在 ad8376f 上均报 top right，depth 为 none、shadow 为 false、两轴为 0。首次样式测试发现窄屏随反馈高度移动 30px，768px 封面只宽 400px。改为窄屏顶部对齐、封面明确占满宽度后，`bash both.sh inspect2 inspect.js` 两端均通过。
- measured：`bash both.sh trace trace.js` 复现切回 1024px 后移动早于 resize 和媒体通知，复位清除了旋转。测试等待两帧再移动。两端均验证双轴方向、链接命中、离开与键盘复位、1023/1024px、2,000px 高卡片、切换减弱动态和模拟触控。
- measured：`bash both.sh inputs inputs.js` 初测第 7 个链接脱离鼠标。`bash both.sh compare-observe compare-observe.js` 复现延迟加载十篇时普通回正过渡让 1911px 卡片上缘到 -99px。修后 `inputs-observe.js` 两端均依次命中 7 个链接，ResizeObserver 回调中上缘已为 64px、动画数为 0。首个布局通知前的 rAF 仍读到旧角度，之后各帧均回正。
- measured：T 中 `bash validate.sh` 退出 0。每个引擎通过 tests/ 下 card-tilt.js、feed-accessibility.js、homepage-layout.js、image-fallback.js。默认字号 320×640 的示例首篇摘要下缘 603px。另各测 16 个宽度 × 5 档字号、24 组四角旋转（最高 7902px）、4 次过渡中命中检查，无溢出或命中失败。
- measured：`tidy -qe index.html`、内联和 4 个测试的 `node --check`、内联脚本 TypeScript 5.9.3 `--strict --allowJs --checkJs --noEmit --target es2020 --lib es2022,dom`、`git diff --check ad8376f 156fadb` 均通过。两浏览器会话已关，lsof 确认 59214 已无监听。
- measured：`python3 check.py` 复核两端各 9 张 PNG 的尺寸、倾斜像素差异和减弱动态时截图逐像素一致。Chrome 选图位于仓库 output/playwright/t9/{before,desktop,desktop-tilt,mobile,compact}.png，cmp 验证副本。全套截图和额外脚本在 T，临时目录可能清理。
- measured：未验证真机、Safari 应用、Firefox、读屏语音、线上订阅或外链响应。截图里的文章为测试内容。

## 下一轮
- measured：TASKS.md 的 T1–T9 均已勾选，QUESTIONS.md 无待答问题，当前无可执行任务。下一轮先读 worker.md，再读 program.md、STATE.md、TASKS.md、QUESTIONS.md 和存在的 AGENTS.md，执行 `grep -nF -- '- [ ]' TASKS.md`。仍为空则按空队列规则记录并退出，否则只做首个未被未答问题阻塞的任务。
