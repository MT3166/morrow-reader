# Third-Party Notices

Morrow Reader is built with Apple system frameworks, including SwiftUI, AppKit, PDFKit, Foundation, Observation, CryptoKit, NaturalLanguage, Security, JavaScriptCore, and UniformTypeIdentifiers. These frameworks are provided with the supported macOS SDK under Apple's applicable license terms.

The repository does not vendor third-party Swift packages.

The translation service catalog and API request formats reference [Cometix Translate](https://cometix.dev/translate) version 1.32.7.113. Morrow Reader implements its adapters in Swift and JavaScript. Both clients use the shared JavaScript protocol code for Google, Bing, and Bilibili. The macOS client runs it through JavaScriptCore. The Cometix Translate userscript and its bundled dependencies are excluded from this repository.

Translation service names and endpoints are referenced for interoperability. Each service has its own terms of use.

The bundled `Reading Sample.pdf` is generated for this project by `scripts/make-sample.py`. The application icon was created for Morrow Reader.

The Windows application bundles [Electron](https://www.electronjs.org/) (MIT) and [PDF.js](https://mozilla.github.io/pdf.js/) (Apache-2.0). Electron distributes Chromium and other components under their respective licenses. The Windows distribution retains the Electron notices and `node_modules/pdfjs-dist/LICENSE`.

For local language detection, Windows bundles [franc-min](https://github.com/wooorm/franc) and its dependencies (MIT), and [opencc-js](https://github.com/nk2028/opencc-js) with OpenCC dictionaries (MIT and Apache-2.0). The distribution retains their licenses under `node_modules/`.
