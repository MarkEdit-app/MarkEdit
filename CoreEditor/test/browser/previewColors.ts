import { EditorView } from '@codemirror/view';
import { globalState } from '../../src/common/store';
import { loadTheme } from '../../src/styling/themes';
import createPreviewOverlay from '../../src/modules/preview/overlay';
import { PreviewType } from '../../src/modules/preview';
import { renderInFrame } from '../../src/modules/preview/frame';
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

    const customized = receive();
    view.dom.style.setProperty('--markedit-editor-background-color', '#203040');
    view.dom.style.setProperty('--markedit-editor-color', '#e0d0c0');
    window.dispatchEvent(new Event('editor-colors-changed'));

    const sample = await customized;
    equal(getComputedStyle(dialog).backgroundColor, 'rgb(32, 48, 64)', 'overlay background');
    equal(getComputedStyle(dialog).color, 'rgb(224, 208, 192)', 'overlay text');
    equal(sample.background, 'rgb(32, 48, 64)', 'frame table background');
    equal(sample.color, 'rgb(224, 208, 192)', 'frame table text');
    equal(sample.custom, 'true', 'frame custom palette marker');

    const restored = receive();
    view.dom.style.removeProperty('--markedit-editor-background-color');
    view.dom.style.removeProperty('--markedit-editor-color');
    window.dispatchEvent(new Event('editor-colors-changed'));

    const after = await restored;
    equal(after.background, baseline.background, 'table background restoration');
    equal(after.color, baseline.color, 'table text restoration');
    equal(after.custom, '', 'table default palette restoration');
    equal(dialog.style.getPropertyValue('--preview-background'), theme.colors.background, 'overlay palette restoration');
  } finally {
    await new Promise<void>(resolve => {
      dialog.addEventListener('close', () => resolve(), { once: true });
      dialog.close();
    });

    style.remove();
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;
    globalState.colors = previousColors;
  }
}
