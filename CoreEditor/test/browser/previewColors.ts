import { EditorView } from '@codemirror/view';
import { globalState } from '../../src/common/store';
import { loadTheme } from '../../src/styling/themes';
import createPreviewOverlay from '../../src/modules/preview/overlay';
import { PreviewType } from '../../src/modules/preview';
import { renderInFrame } from '../../src/modules/preview/frame';
import { PreviewWidget } from '../../src/styling/views';
import previewCss from '../../src/modules/preview/index.css?raw';

export async function runPreviewColors() {
  const previousEditor = window.editor;
  const previousColors = globalState.colors;
  const theme = loadTheme('night-owl');
  const view = new EditorView({ doc: 'Preview colors', parent: document.body, extensions: theme.extension });
  window.editor = view;
  globalState.colors = theme.colors;
  const style = document.head.appendChild(document.createElement('style'));
  style.textContent = previewCss;

  const iconHost = view.dom.appendChild(document.createElement('div'));
  iconHost.textContent = 'mermaid';
  iconHost.style.fontSize = '18px';

  const widget = new PreviewWidget('test', PreviewType.table, 0);
  const widgetDOM = iconHost.appendChild(widget.toDOM(view));
  widgetDOM.style.transition = 'none';

  const button = widgetDOM.querySelector<HTMLElement>('.cm-md-previewButton');
  if (button === null) {
    throw new Error('Preview button was not created');
  }

  const originalImage = getComputedStyle(button).backgroundImage;
  const frame = createPreviewOverlay(PreviewType.table);
  if (frame === undefined) {
    throw new Error('Preview overlay did not open');
  }

  const dialog = frame.closest('dialog');
  if (dialog === null) {
    throw new Error('Missing preview dialog');
  }

  const receive = () => new Promise<{ color: string; background: string; custom: string }>((resolve, reject) => {
    const timeout = setTimeout(() => {
      window.removeEventListener('message', listener);
      reject(new Error('Preview color sample timed out'));
    }, 5000);

    const listener = (event: MessageEvent<Record<string, unknown> | null>) => {
      if (event.source === frame.contentWindow && event.data?.type === 'preview-color-sample') {
        clearTimeout(timeout);
        window.removeEventListener('message', listener);

        const { color, background, custom } = event.data;
        if (typeof color !== 'string' || typeof background !== 'string' || typeof custom !== 'string') {
          reject(new Error('Invalid preview color sample'));
        } else {
          resolve({ color, background, custom });
        }
      }
    };

    window.addEventListener('message', listener);
  });

  const equal = (actual: string, expected: string, label: string) => {
    if (actual !== expected) {
      throw new Error(`${label}: expected ${expected}, received ${actual}`);
    }
  };

  try {
    const initial = receive();
    renderInFrame(frame, async container => {
      container.innerHTML = '<table><tbody><tr><td>preview</td></tr><tr><td>row</td></tr></tbody></table>';
      const sample = () => {
        const table = container.querySelector('table');
        if (table === null) {
          throw new Error('Missing preview table');
        }

        const computed = getComputedStyle(table);
        parent.postMessage({
          type: 'preview-color-sample',
          color: computed.color,
          background: computed.backgroundColor,
          custom: getComputedStyle(document.documentElement).getPropertyValue('--preview-custom-colors'),
        }, '*');
      };

      window.addEventListener('message', event => {
        if (event.source === parent && event.data?.type === 'preview-colors') {
          setTimeout(sample, 0);
        }
      });
    }, '');

    const baseline = await initial;
    equal(baseline.custom, '', 'preview original table palette');
    widgetDOM.dispatchEvent(new MouseEvent('mouseenter'));

    const originalHover = widgetDOM.style.background;
    const bounds = () => JSON.stringify([widgetDOM, button].map(element => element.getBoundingClientRect().toJSON()));
    const originalBounds = bounds();

    const customized = receive();
    view.dom.style.setProperty('--markedit-editor-background-color', '#203040');
    view.dom.style.setProperty('--markedit-editor-color', '#e0d0c0');
    view.dom.style.setProperty('--markedit-preview-button-hover-background-color', '#aabbcc');
    window.dispatchEvent(new Event('editor-colors-changed'));

    const sample = await customized;
    equal(getComputedStyle(dialog).backgroundColor, 'rgb(32, 48, 64)', 'overlay background');
    equal(getComputedStyle(dialog).color, 'rgb(224, 208, 192)', 'overlay text');
    equal(sample.background, 'rgb(32, 48, 64)', 'frame table background');
    equal(sample.color, 'rgb(224, 208, 192)', 'frame table text');
    equal(sample.custom, 'true', 'frame custom palette marker');
    if (!decodeURIComponent(button.style.backgroundImage).includes('#e0d0c0')) {
      throw new Error('Preview icon did not follow the editor color');
    }

    equal(getComputedStyle(widgetDOM).backgroundColor, 'rgb(170, 187, 204)', 'preview hover color');
    equal(bounds(), originalBounds, 'unchanged preview button geometry');

    view.dom.style.setProperty(
      '--markedit-preview-button-color',
      'currentColor',
    );

    for (const color of ['rgb(18, 52, 86)', 'rgb(101, 67, 33)']) {
      button.style.color = color;
      widgetDOM.dispatchEvent(new MouseEvent('mouseenter'));
      if (!decodeURIComponent(button.style.backgroundImage).includes(color)) {
        throw new Error('Preview currentColor did not resolve before caching the SVG');
      }
    }

    view.dom.style.setProperty('--markedit-preview-button-color', 'color-mix(in srgb, CurrentColor 50%, transparent)');
    widgetDOM.dispatchEvent(new MouseEvent('mouseenter'));
    if (!decodeURIComponent(button.style.backgroundImage).includes('color-mix(in srgb, rgb(101, 67, 33) 50%, transparent)')) {
      throw new Error('Preview nested currentColor did not resolve in the editor context');
    }

    button.style.removeProperty('color');
    view.dom.style.removeProperty('--markedit-preview-button-color');

    const restored = receive();
    view.dom.style.removeProperty('--markedit-editor-background-color');
    view.dom.style.removeProperty('--markedit-editor-color');
    view.dom.style.removeProperty('--markedit-preview-button-hover-background-color');
    window.dispatchEvent(new Event('editor-colors-changed'));

    const after = await restored;
    equal(after.background, baseline.background, 'table background restoration');
    equal(after.color, baseline.color, 'table text restoration');
    equal(after.custom, '', 'table default palette restoration');
    equal(dialog.style.getPropertyValue('--preview-background'), theme.colors.background, 'overlay palette restoration');
    equal(getComputedStyle(button).backgroundImage, originalImage, 'preview icon restored');
    equal(widgetDOM.style.background, originalHover, 'preview hover restored');
    widgetDOM.dispatchEvent(new MouseEvent('mouseleave'));
    equal(widgetDOM.style.background, '', 'preview hover removed on leave');

    widget.destroy(widgetDOM);
    view.dom.style.setProperty('--markedit-preview-button-color', '#123456');
    window.dispatchEvent(new Event('editor-colors-changed'));
    equal(button.style.backgroundImage, '', 'destroyed preview button stops observing');
    view.dom.style.removeProperty('--markedit-preview-button-color');
  } finally {
    await new Promise<void>(resolve => {
      dialog.addEventListener('close', () => resolve(), { once: true });
      dialog.close();
    });

    style.remove();
    widget.destroy(widgetDOM);
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;
    globalState.colors = previousColors;
  }
}
