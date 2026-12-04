import { EditorView } from '@codemirror/view';
import { globalState } from '../../src/common/store';
import { loadTheme } from '../../src/styling/themes';
import { PreviewWidget } from '../../src/styling/views';
import previewCss from '../../src/modules/preview/index.css?raw';

export function runPreviewColors() {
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

  const widget = new PreviewWidget(0);
  const widgetDOM = iconHost.appendChild(widget.toDOM(view));
  widgetDOM.style.transition = 'none';

  const button = widgetDOM.querySelector<HTMLElement>('.cm-md-previewButton');
  if (button === null) {
    throw new Error('Preview button was not created');
  }

  const originalImage = getComputedStyle(button).backgroundImage;
  const equal = (actual: string, expected: string, label: string) => {
    if (actual !== expected) {
      throw new Error(`${label}: expected ${expected}, received ${actual}`);
    }
  };

  try {
    widgetDOM.dispatchEvent(new MouseEvent('mouseenter'));

    const originalHover = widgetDOM.style.background;
    const bounds = () => JSON.stringify([widgetDOM, button].map(element => element.getBoundingClientRect().toJSON()));
    const originalBounds = bounds();

    view.dom.style.setProperty('--markedit-editor-background-color', '#203040');
    view.dom.style.setProperty('--markedit-editor-color', '#e0d0c0');
    view.dom.style.setProperty('--markedit-preview-button-hover-background-color', '#aabbcc');
    window.dispatchEvent(new Event('editor-colors-changed'));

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

    view.dom.style.removeProperty('--markedit-editor-background-color');
    view.dom.style.removeProperty('--markedit-editor-color');
    view.dom.style.removeProperty('--markedit-preview-button-hover-background-color');
    window.dispatchEvent(new Event('editor-colors-changed'));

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
    style.remove();
    widget.destroy(widgetDOM);
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;
    globalState.colors = previousColors;
  }
}
