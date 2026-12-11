import { AnnotationEditorType, AnnotationMode, getDocument, GlobalWorkerOptions, OPS, PDFDataRangeTransport }
  from './node_modules/pdfjs-dist/build/pdf.mjs';
import { EventBus, PDFFindController, PDFLinkService, PDFViewer } from './node_modules/pdfjs-dist/web/pdf_viewer.mjs';

export { OPS };

const assets = new URL('./node_modules/pdfjs-dist/', import.meta.url);
const asset = relative => new URL(relative, assets).href;
const chunkSize = 128 * 1024;
GlobalWorkerOptions.workerSrc = asset('build/pdf.worker.mjs');

class FileTransport extends PDFDataRangeTransport {
  constructor(file, first, onError) {
    super(file.size, first, true, file.name);
    this.id = file.id;
    this.onError = onError;
  }

  async requestDataRange(begin, end) {
    try {
      const bytes = new Uint8Array(end - begin);
      const maxRange = 4 * 1024 * 1024;
      for (let start = begin; start < end && !this.aborted; start += maxRange) {
        const part = await window.reader.readRange(this.id, start, Math.min(start + maxRange, end));
        if (!(part instanceof Uint8Array) || !part.length) throw new Error('Unreadable file range');
        bytes.set(part, start - begin);
      }
      if (!this.aborted) this.onDataRange(begin, bytes);
    } catch {
      if (!this.aborted) this.onError();
    }
  }

  abort() { this.aborted = true; }
}

export async function loadDocument(file, onError) {
  const first = await window.reader.readRange(file.id, 0, Math.min(chunkSize, file.size));
  if (!(first instanceof Uint8Array) || !first.length) throw new Error('Unreadable file');
  return getDocument({ range: new FileTransport(file, first, onError), rangeChunkSize: chunkSize, disableAutoFetch: true, disableStream: true,
    cMapUrl: asset('cmaps/'), standardFontDataUrl: asset('standard_fonts/'), wasmUrl: asset('wasm/'), iccUrl: asset('iccs/'),
    useWorkerFetch: false, enableXfa: false });
}

export function makeViewer(container) {
  const events = new EventBus();
  const links = new PDFLinkService({ eventBus: events, ignoreDestinationZoom: true });
  links.externalLinkEnabled = false;
  const find = new PDFFindController({ eventBus: events, linkService: links });
  const viewer = new PDFViewer({ container, eventBus: events, linkService: links, findController: find,
    annotationMode: AnnotationMode.ENABLE, annotationEditorMode: AnnotationEditorType.DISABLE, enableAutoLinking: false,
    imageResourcesPath: asset('web/images/') });
  links.setViewer(viewer);
  return { events, links, viewer };
}
