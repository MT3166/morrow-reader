# macOS PDF 阅读器首版实施计划

翻译后端已由 [API 实施计划](2026-12-01-translation-apis.md) 更新。

- `ReaderModel.swift` 管理 PDF、目录、页码、选区和译文。用实际 PDFKit 文档验证目录解析和文件替换，用确定性的结果验证过期请求无法覆盖新选区。
- `PDFCanvas.swift` 使用 AppKit PDFView 提供原文、选择、搜索匹配选区和分页定位。`ReaderView.swift` 连接原生三栏和工具栏。`TranslationWork.swift` 将当前选区发送给所选翻译 API。
- `scripts/build-app.sh` 构建 Swift Package 并打包 `.app`。用 `swift test` 验证模型，用示例 PDF 和本地 macOS 窗口验证实际划选、翻页、收起目录及翻译。

用户确认 macOS 原生和系统阅读器常用布局。首版使用简体中文译文，PDF 在本机读取，翻译通过所选网络 API 完成。示例 PDF 由项目生成，初始译文明确标记为示例。扫描版支持阅读，文字选取依赖文档的文本层。
