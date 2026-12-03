# Morrow Reader

Morrow Reader 是一款 macOS PDF 阅读器。左侧可以展开、收起和跳转 PDF 内置目录，中间保留原文，右侧显示所选原文和简体中文译文。

Morrow Reader 是开源软件，采用 [MIT License](LICENSE)。

## 功能

- 在同一窗口中对齐 PDF 目录、原文和划词翻译结果。
- 支持多个 PDF 标签，并记住标签顺序、当前文件和阅读位置。
- 按 **⌘F** 搜索 PDF 文本，独立显示匹配高亮和跳转计数，搜索不会触发翻译。
- 通过 Google、Bing、哔哩哔哩以及可按需配置的翻译 API 翻译划选文字。
- 支持加密 PDF、最近打开文件和应用重启后的会话恢复。
- 使用 macOS Keychain 保存需要配置的翻译服务凭据。

## 打开应用

从 [GitHub Releases](https://github.com/MT3166/morrow-reader/releases) 下载 DMG，打开后把 Morrow Reader 拖到「应用程序」文件夹。当前下载面向 Apple Silicon 和 macOS 15 或更新版本。

当前安装包使用本机临时签名，尚未经过 Apple 公证。首次打开时，macOS 可能提示无法验证开发者。请在「系统设置 → 隐私与安全性」中选择「仍要打开」。下载说明见 [macOS builds](docs/RELEASES.md)。

也可以从源码构建：

需要 macOS 15 或更新版本。使用 Swift 6 工具链在项目目录构建并打开应用。

```sh
./scripts/build-app.sh
open 'dist/Morrow Reader.app'
```

应用图标位于 `Sources/MorrowReader/Resources/MorrowReaderIcon.png`，构建脚本会生成完整尺寸的 `.icns` 并写入应用包。

构建产物位于 `dist/`，不会提交到仓库。发布包由 `./scripts/package-release.sh` 生成，包含 DMG、ZIP 和 SHA-256 校验文件。

用 **⌘O** 一次选择多个 PDF，或把文件拖到阅读区。PDF 会在顶部以标签显示，重复打开同一文件会切回已有标签。点击标签或按 **⌃Tab / ⌃⇧Tab** 切换，按 **⌘W** 关闭当前标签。切换标签时保留选区和译文。关闭标签或退出应用后，再打开同一路径的 PDF，应用会恢复上次的页面、页内位置和缩放设置。

重启时会自动恢复退出前仍打开的 PDF 标签，包括标签顺序、当前文件和每份文档的阅读进度。文件无法读取时会提示，并继续恢复其余标签。加密 PDF 重新输入密码后可继续阅读。

在菜单栏选择「文件 → 最近打开」，可以重新打开最近的 10 份 PDF。同一文件再次打开会排到最上方。记录保存在本机，退出应用后仍可使用。选择「清除记录」可清空列表。

在右栏选择翻译服务，首次使用每家服务时点击「启用当前服务」。之后拖选文字或双击单词，右栏会自动显示简体中文译文。

按 **⌘F** 在 PDF 内查找，输入框会直接获得键盘焦点。搜索条显示当前匹配和总数，按 Return 或上下箭头循环跳转，按 Escape 关闭。查找不会替换右栏已有的划词结果，也不会把搜索词发送到翻译服务。

双击顶部空白区域可以切换窗口缩放，单击空白区域并拖动可以移动窗口。

「编辑」菜单保留 macOS 原生的撤销、重做、剪切、拷贝、粘贴和全选命令。选中的 PDF 原文、右栏摘录和译文都可以按常规快捷键复制。

拖动原文两侧的分隔线可调整各栏宽度，应用会记住左右栏的宽度。用工具栏上的放大、缩小按钮或 **⌘+ / ⌘−** 缩放 PDF。在「显示 → 缩放比例」选择倍率，也可在「显示」菜单选择「适合宽度」。按 **⌘0** 恢复 100%。

右栏提供 7 个内置入口和 29 个配置模板，服务目录参考 Cometix Translate。Google 翻译、Bing 和默认的哔哩哔哩 Index-Translate 可直接启用。其他服务在右栏选择后，按界面填写地址、模型、密钥或区域。

| 服务 | 配置方式 |
| --- | --- |
| Google 翻译 2 | 填写获授权使用的网页翻译 API 密钥。 |
| 豆包、豆包 · 火山、豆包 · 微软 | 填写本人豆包网页的有效会话 Cookie。会话过期后更新配置。 |
| DeepL、Azure AI Translator、Google Cloud、彩云小译、牛翻译 | 填写对应 API 密钥。Azure AI Translator 按资源填写区域。 |
| 百度翻译、腾讯翻译、有道翻译、有道智云 AI | 填写应用 ID 和密钥。腾讯翻译可配置区域。 |
| DeepLX、混元翻译、腾讯交互翻译 | 填写你的服务地址。可使用本机 HTTP 地址，远程地址用 HTTPS。腾讯交互翻译还需 Client Key。 |
| OpenAI Chat、OpenAI Responses、Azure OpenAI、Gemini、Claude、Qwen MT 及兼容服务 | 填写密钥与可用模型。Azure OpenAI 使用部署名称与 Azure 资源地址。 |

网页接口可能限流或变更。有凭据的服务请使用自己账户当前可用的模型。切换服务或修改服务地址后，右栏会在必要时再次要求启用。

首次启动会展示四页示例 PDF 和一条标记为示例的译文，也可以在「文件 → 打开阅读示例」重新打开。扫描件可以正常阅读，划词需要 PDF 包含文字层。

## 隐私

PDF 文件在本机读取和渲染。启用翻译服务后，当前划选的文字会发送给所选服务。使用彩云小译翻译少于 12 个字符的选区时，应用可在本机读取当前页开头最多 1,000 个字符来识别源语言，翻译请求提交的是选区文字和识别出的语言。搜索词、阅读位置和最近打开记录留在本机。翻译凭据保存在 macOS Keychain。

## 项目结构

| 路径 | 内容 |
| --- | --- |
| `Sources/MorrowReader/` | macOS 应用、PDF 阅读和翻译服务实现 |
| `Tests/MorrowReaderTests/` | 模型、工作区、查找、布局和翻译适配器等测试 |
| `scripts/` | 构建、测试、图标和示例文档脚本 |
| `docs/` | 设计与实施记录 |
| `PRODUCT.md` / `DESIGN.md` | 产品能力和视觉约定 |

## 验证

```sh
./scripts/test.sh
```

`./scripts/build-app.sh` 生成当前机器架构的 `.app`，并执行本地签名检查。可以将 `.app` 拷贝到「应用程序」文件夹。跨机器公开分发需要 Developer ID 签名及 Apple 公证。

## 贡献

开发说明和提交要求见 [CONTRIBUTING.md](CONTRIBUTING.md)。第三方依赖与资源说明见 [THIRD_PARTY.md](THIRD_PARTY.md)。
