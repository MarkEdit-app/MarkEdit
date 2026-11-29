import type { EditorView } from '@codemirror/view';
import { WidgetView } from './types';
import { PreviewType } from '../../modules/preview';
import { observePreviewColors } from '../../modules/preview/colors';
import { globalState } from '../../common/store';
import { adjustAlpha, createPreviewButtonImage } from '../helper';

const colorObservers = new WeakMap<HTMLElement, { stopObserving(): void }>();

/**
 * Widget used to show a [preview] button after some contents, such as mermaid diagrams.
 */
export class PreviewWidget extends WidgetView {
  constructor(private readonly code: string, private readonly type: PreviewType, pos: number) {
    super(pos);
  }

  toDOM(view: EditorView) {
    const span = document.createElement('span');
    span.className = 'cm-md-previewWrapper';

    const button = span.appendChild(document.createElement('span'));
    button.dataset.code = this.code;
    button.dataset.type = this.type;

    button.title = window.config.localizable?.previewButtonTitle ?? '';
    button.className = 'cm-md-previewButton';

    let hovered = false;
    let lastColor = '';
    const updateColors = () => {
      if (!span.isConnected) {
        return;
      }

      const style = getComputedStyle(button);
      const color = (() => {
        const configured = style.getPropertyValue('--markedit-preview-button-color').trim()
          || style.getPropertyValue('--markedit-syntax-comment-color').trim()
          || style.getPropertyValue('--markedit-editor-color').trim();
        return configured.replace(/\bcurrentcolor\b/gi, style.color);
      })();

      if (color !== lastColor) {
        if (color !== '') {
          button.style.backgroundImage = createPreviewButtonImage(color);
        } else {
          button.style.removeProperty('background-image');
        }

        lastColor = color;
      }

      if (hovered) {
        const custom = style.getPropertyValue('--markedit-preview-button-hover-background-color').trim();
        const editorStyle = getComputedStyle(view.dom);
        const text = editorStyle.getPropertyValue('--markedit-editor-color').trim() !== ''
          ? getComputedStyle(view.contentDOM).color
          : globalState.colors?.text ?? '#666666';
        span.style.background = custom || adjustAlpha(text, 0.125);
      }
    };

    span.addEventListener('mouseenter', () => {
      hovered = true;
      updateColors();
    });

    span.addEventListener('mouseleave', () => {
      hovered = false;
      span.style.background = '';
    });

    // toDOM runs before the widget is attached, so resolve inherited CSS after insertion
    const initialUpdate = setTimeout(updateColors, 0);
    const observer = observePreviewColors(updateColors);
    colorObservers.set(span, {
      stopObserving() {
        clearTimeout(initialUpdate);
        observer.stopObserving();
      },
    });

    return span;
  }

  destroy(dom: HTMLElement) {
    colorObservers.get(dom)?.stopObserving();
    colorObservers.delete(dom);
  }

  eq(other: PreviewWidget) {
    return other.code === this.code && other.type === this.type && other.pos === this.pos;
  }

  ignoreEvent() {
    return false;
  }
}

/**
 * Widget used to render line breaks as visible characters.
 */
export class LineBreakWidget extends WidgetView {
  constructor(pos: number) {
    super(pos);
  }

  toDOM() {
    const span = document.createElement('span');
    span.className = 'cm-visibleLineBreak';
    span.setAttribute('content', window.config.visibleLineBreakCharacter ?? '¬');
    return span;
  }

  eq(other: LineBreakWidget) {
    return other.pos === this.pos;
  }
}
