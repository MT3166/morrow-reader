# Changelog

## 0.7.3 - 2026-12-24

- Fixed a macOS launch crash when opening the installed app outside its build directory. The reader now loads the translation script and sample PDF from the app’s Resources directory.
- The macOS release workflow launches the app from the mounted DMG and checks that a PDF page is visible and the translation catalog loads before uploading packages.

## 0.7.2 - 2026-12-24

- Check for stable releases on macOS and Windows at startup, every six hours and on demand. The reader checks AtomGit first and falls back to GitHub when the release information or platform download is unavailable.
- Open the appropriate installer or portable download in the browser after confirmation. Both platforms include a GitHub backup link in the Help menu.

## 0.7.1 - 2026-12-24

- Stream Bilibili Index-Translate results for selections and immersive reading on Windows and macOS. Interrupted translations retain their partial text for review and retry.
- Split long inputs at sentence boundaries, retry transient gateway errors once and allow up to 120 seconds per Bilibili request.
- Choose the 2B, 9B or 35B-A3B model in translation settings. Existing custom model names remain supported.

## 0.7.0 - 2026-12-24

- Read the PDF and its translation side by side on macOS and Windows. Immersive mode opens with equal panes, hides the sidebar and translation settings, and synchronizes scrolling and keyboard navigation across pages.
- Added original-layout and reflow translation on macOS, with separate page translation consent, an optional second provider and next-page pretranslation.
- Right-click a PDF tab to copy its path, reveal the file in Finder or File Explorer, or close the tab.

## 0.6.3 - 2026-12-23

- Zoom the PDF around the pointer with Ctrl and the mouse wheel on Windows, or Control or Command and the wheel on macOS.

## 0.6.2 - 2026-12-23

- The Windows installer now registers Morrow Reader as a candidate in PDF Open With and Default Apps, preserving the user's current default.
- The Windows File menu can register the portable reader and open its Default Apps settings page.

## 0.6.0 - 2026-12-11

- Added a Windows 11 x64 reader build with PDF tabs, session recovery, navigation, search, and the macOS translation service catalog.
- Added experimental Windows page translation with original-layout and reflow views, optional second-engine concurrency, and next-page pretranslation.
- Refined Windows toolbars, icons, dark mode, and resizable panes.
- Added in-app Doubao sign-in on both platforms. All three Doubao entries share the app's web session.
- Added a Windows installer and an update flow for signed installer builds.

## 0.5.0 - 2026-12-10

- Added editable custom outlines for PDFs without an embedded outline. Chapter detection runs locally and handles common two-column layouts and wrapped headings. Custom entries are saved for reopening the same PDF.
- Added a page thumbnail sidebar with click-to-jump navigation and a highlight that follows the current page.
- Added saved translation directions for Simplified Chinese and English, with automatic source detection as an option.
- Separated PDF zoom controls from the titlebar drag area. The percentage button opens zoom presets inside the reader window, including when it is maximized.

## 0.4.4 - 2026-12-03

- Restored double-click window maximization from the custom titlebar.
- Added a readable fallback when maximum and normal window sizes were previously identical.
- Placed the Open PDF button beside the tabs and kept it visible when the tab strip scrolls.
- Moved PDF zoom presets to the View menu so they can be selected in maximized windows.

## 0.4.3 - 2026-12-02

First public source release.

- Added MIT licensing and contribution documentation.
- Published an Apple Silicon DMG and ZIP for macOS 15 or newer.
- The initial builds use an ad-hoc signature and are not notarized.

## 0.4.3

- Restored the native macOS editing commands so PDF text and translation results can be copied normally.
- Preserved PDF search alongside native undo, redo, cut, copy, paste, and select-all commands.

## 0.4.2

- Made Command-F focus the PDF search field immediately.
- Kept search results isolated from selection translation.
- Cleared temporary search selections when closing search.

## 0.4.1

- Added in-document PDF search with match counts and cyclic navigation.

## 0.4.0

- Added the Morrow Reader application icon.

## 0.3.5

- Restored all PDF tabs after relaunch, including tab order and the selected tab.

## 0.3.4

- Restored page, viewport, and zoom settings when reopening a PDF.

## 0.3.3

- Added a recent-files menu with persistent local history.

## 0.3.2

- Consolidated the window controls, PDF tabs, and reading controls into one toolbar row.

## 0.3.1

- Reduced translation panel typography and improved long-text wrapping.

## 0.3.0

- Added API-based translation providers.
- Added resizable document, outline, and translation panes.
- Added multiple PDF tabs.
