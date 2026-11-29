import type { ModuleLoader } from '../renderers/loadModule';
import { observePreviewColors, previewColors } from '../colors';
import scriptTemplate from './script.js?raw';
import styleTemplate from './style.css?raw';

export type Renderer = (container: HTMLElement, code: string, loadModule: ModuleLoader) => Promise<void>;

export function renderInFrame(frame: HTMLIFrameElement, renderer: Renderer, code: string): void {
  const updateColors = () => {
    const colors = previewColors();
    if (colors !== undefined) {
      frame.contentWindow?.postMessage({ type: 'preview-colors', ...colors }, '*');
    }
  };

  const rendered = (event: MessageEvent) => {
    if (event.source !== frame.contentWindow || event.data?.type !== 'preview-rendered') {
      return;
    }

    frame.removeAttribute('aria-busy');
    window.removeEventListener('message', rendered);
  };

  window.addEventListener('message', rendered);
  const colorObserver = observePreviewColors(updateColors);

  frame.addEventListener('preview-close', () => {
    window.removeEventListener('message', rendered);
    colorObserver.stopObserving();
  }, { once: true });

  frame.addEventListener('load', () => {
    frame.contentWindow?.postMessage({ type: 'render-preview', code }, '*');
    updateColors();
  }, { once: true });

  frame.setAttribute('aria-busy', 'true');
  frame.srcdoc = createFrameDocument(renderer);
}

function createFrameDocument(renderer: Renderer): string {
  const frameDocument = document.implementation.createHTMLDocument('');
  frameDocument.documentElement.lang = 'en';

  const colors = previewColors();
  if (colors !== undefined) {
    frameDocument.documentElement.style.setProperty('--preview-background', colors.background);
    frameDocument.documentElement.style.setProperty('--preview-text', colors.text);

    if (colors.custom === true) {
      frameDocument.documentElement.style.setProperty('--preview-custom-colors', 'true');
    }
  }

  const charset = frameDocument.createElement('meta');
  charset.setAttribute('charset', 'UTF-8');

  const viewport = frameDocument.createElement('meta');
  viewport.name = 'viewport';
  viewport.content = 'width=device-width, initial-scale=1.0';

  const policy = frameDocument.createElement('meta');
  policy.httpEquiv = 'Content-Security-Policy';
  policy.content = "default-src 'none'; script-src 'unsafe-inline' https://cdn.jsdelivr.net; style-src 'unsafe-inline' https://cdn.jsdelivr.net; font-src https://cdn.jsdelivr.net; img-src https: data:";

  const style = frameDocument.createElement('style');
  style.textContent = styleTemplate;

  const container = frameDocument.createElement('div');
  container.id = 'container';

  const script = frameDocument.createElement('script');
  script.type = 'module';
  script.textContent = scriptTemplate.replace(
    'globalThis.__MARKEDIT_PREVIEW_RENDERER__',
    `(${renderer.toString()})`,
  );

  frameDocument.head.append(charset, viewport, policy, style);
  frameDocument.body.append(container, script);
  return `<!DOCTYPE html>\n${frameDocument.documentElement.outerHTML}`;
}
