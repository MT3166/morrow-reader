---
version: 1
slug: "sources-morrowreader-readerview-swift"
primary_target: "Sources/MorrowReader/ReaderView.swift"
related_targets: ["Sources/MorrowReader/PDFCanvas.swift"]
---

# PDF 阅读窗口

## Mode

Operate

## Direction contract

**THESIS.** 在同一扇 macOS 窗口完成原文阅读与查词，右侧作为固定的翻译检查器。

**OWN-WORLD.** 原生灰侧栏、白色 PDF 页面、系统蓝选中状态与细分隔线。界面采用系统字体，页面保留 PDF 自带字形。

**STORY.** 打开 PDF，通过目录或翻页定位。选中文字后，右栏呈现来源页码、原文摘录与中文译文，保持阅读位置。

**FIRST VIEWPORT.** 窗口按钮、PDF 标签、打开、翻页和缩放共用一条顶部横栏。左侧可收起的目录，中心可选择的原文，右侧显示翻译进度和内容。

**FORM.** 用户选择原生阅读器常见布局，seed:47b33610e4f0b42d。

**FINISH.** unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
