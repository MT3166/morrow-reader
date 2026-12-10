# Product

<!-- impeccable:product-schema 1 -->

## Platform

macOS

## Stack

SwiftUI、AppKit 和 PDFKit。通过 Swift 适配器调用翻译 API，服务目录参考 Cometix Translate，凭据配置存入 macOS 钥匙串。

## Users

正在阅读 PDF，遇到需要即刻翻译的词句的读者。

## Product Purpose

读者在原文直接划选文字，右栏显示对应译文，读者可在原页继续阅读。

## Capabilities and Constraints

- 左侧可在目录和页面缩略图之间切换，也可收起。无内置目录时可从文字层识别章节并手动编辑。中间为原生渲染的 PDF。右侧专用于当前选区和译文。
- 同一窗口可打开多个 PDF 标签。每个标签在本次运行中保留自己的阅读位置、缩放、选区和译文。
- 支持在 PDF 文本层内查找，显示匹配总数并循环跳转；查找操作不会触发翻译请求。
- 支持简体中文和英语间切换翻译方向，默认自动识别原文语言并译为简体中文。
- PDF 文件在本机打开。读者首次启用服务后，应用只将当前选区发送给该服务。
- 右栏包含 7 个内置入口与 29 个配置模板，默认选择哔哩哔哩。Google 翻译、Bing、哔哩哔哩可直接启用，其他服务按要求提供自己的配置、密钥或会话。

## Brand Commitments

用户选择常见的 macOS 阅读器布局。遵循原生窗口、工具栏、目录和阅读操作习惯。
