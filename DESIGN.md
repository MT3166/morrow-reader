---
name: Morrow Reader
description: macOS 原生 PDF 阅读和划词翻译窗口
colors:
  accent: AccentColor
  reading-mat: Canvas
  panel: Canvas
  text: CanvasText
typography:
  selection:
    fontFamily: ui-serif
    fontSize: 14px
  translation:
    fontFamily: system-ui
    fontSize: 15px
rounded:
  outline-selection: 6px
spacing:
  outline-inset: 10px
  panel-heading-inset: 17px
  translation-inset: 20px
  translation-section: 22px
components:
  outline:
    width: 205px
  translation:
    width: 310px
  pane-heading:
    height: 50px
---

## Overview

沿用 macOS 的窗口按钮与菜单。原文是窗口中最大的工作区，目录和翻译可以并行使用。新增选区直接更新右栏。

## Colors

颜色来自 macOS 的语义色。目录采用 `controlBackgroundColor`，PDF 画布采用 `underPageBackgroundColor`，译文区采用 SwiftUI 的 `background`。当前目录项使用系统强调色的 15% 不透明度。文本使用系统前景色，补充信息采用次要前景色。

## Typography

面板标题使用系统 headline，目录项使用 callout，页码使用 caption 与等宽数字。右栏原文摘录采用 14 pt 系统衬线体，译文为 15 pt 系统字体。PDF 页面由 PDFKit 渲染，保留文档自带字体和版式。

## Layout

窗口按钮、PDF 标签、打开、翻页和缩放共用一条 36 pt 高的顶部横栏。文件名显示在标签上。标签过多时横向滚动，横栏留有拖动窗口的位置。目录初始宽 205 pt，可收起。右栏初始宽 310 pt，独立滚动。两侧分隔线均可拖动，应用记住侧栏宽度并为中间原文保留至少 320 pt。窗口最小为 860 × 520 pt。

标签区和阅读工具之间留有独立的窗口拖动区。该区域内双击可最大化或还原窗口。右侧缩放组件包含缩小、倍率按钮和放大。点击倍率会在阅读窗口内展开适合宽度和固定比例，选择一项、点击外侧或按 Esc 可收起。

编辑命令以 macOS 原生命令组为基准，只在其后追加 PDF 查找。应用不自绘第二套撤销、拷贝、粘贴或全选，避免菜单重复及快捷键在实际响应链中失效。

PDF 内查找条只在查找时出现于原文顶部，高度 34 pt，并在上方留 10 pt 间距。匹配总数和当前位置以等宽数字显示，上下跳转和关闭使用系统符号。搜索高亮采用系统蓝图层的 16% 背景，当前匹配为 42%，与右栏划词选区互为独立的视觉状态。

## Shapes

分隔线有 8 pt 的操作区域，悬停或拖动时以系统强调色和水平调整指针反馈。当前目录项的背景圆角为 6 pt。按钮使用原生控件和 SF Symbols。

应用图标的深蓝圆角方形承载展开的暖色纸页。左侧选中线和右侧系统蓝的译文轨迹形成对照，不包含文字。母版使用透明外缘并保留 Dock 缩放空间；图标的圆角方形和阴影由图像本身绘制，以保持 Finder 与 Dock 中的一致轮廓。

## Components

左栏顶部用分段控件切换「目录 / 页面」。目录条目由标题、页码和可选展开控件组成。页面视图按页连续排列缩略图和页码，使用系统强调色高亮当前页。翻译面板顶部使用原生下拉列表选择服务和翻译方向，齿轮打开所选服务的配置表单。下方显示来源页码、原文摘录、目标语言、译文和复制操作。服务启用、加载、错误和重试都在右栏内处理。

无内置目录时，左栏提供「生成目录」和「添加章节」。自定义条目右侧的铅笔打开侧栏内的标题和页码表单，目录仍可用于跳转。已有自定义目录时，目录视图顶部提供重新生成和添加章节按钮。

查找条由查找字段、`当前 / 总数`、上一匹配、下一匹配和关闭组成。字段使用原生文本输入以接管 PDFView 的 first responder，按 Command-F 后可直接键入。按 Return 和向下按钮进入下一匹配，按向上按钮进入上一匹配。查找为空或无结果时禁用导航，按 Escape 关闭并清除临时选区与高亮。搜索命中不更新右栏选区，只有用户在 PDF 中重新选词时才发送翻译请求。
