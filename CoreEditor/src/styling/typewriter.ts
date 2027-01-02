import { EditorView, Rect, ViewPlugin } from '@codemirror/view';

export const typewriterPadding = ViewPlugin.fromClass(class {
  constructor(private readonly view: EditorView) {
    this.update();
  }

  update() {
    if (!window.config.typewriterMode) {
      this.view.contentDOM.style.removeProperty('--typewriter-top-padding');
      this.view.contentDOM.style.removeProperty('--typewriter-bottom-padding');
      return;
    }

    this.view.requestMeasure({
      key: this,
      read: measurePadding,
      write: padding => {
        if (padding === undefined || !window.config.typewriterMode) {
          return;
        }

        const style = this.view.contentDOM.style;
        setPadding(style, '--typewriter-top-padding', padding.top);
        setPadding(style, '--typewriter-bottom-padding', padding.bottom);
      },
    });
  }
});

function measurePadding(view: EditorView) {
  // CodeMirror can retain an offscreen caret without its heading styles
  const first = view.viewport.from === 0 ? view.coordsAtPos(0) : null;
  const last = view.coordsAtPos(view.state.doc.length);
  if (first === null && last === null) {
    return undefined;
  }

  const style = getComputedStyle(view.contentDOM);
  const currentTop = parseFloat(style.paddingTop);

  // The first caret's centered scroll offset should round down to zero
  const top = first === null
    ? undefined
    : Math.max(0, Math.ceil(currentTop - centeredScrollTop(view, first)));

  if (last === null) {
    return { top };
  }

  const caretCenter = (last.top + last.bottom) / 2;
  const belowCaret = (view.contentDOM.getBoundingClientRect().bottom - caretCenter) / view.scaleY - parseFloat(style.paddingBottom);

  // WebKit truncates scrollTop but rounds scrollHeight. Account for both padding changes in this pass
  const targetOffset = centeredScrollTop(view, last) + (top === undefined ? 0 : top - currentTop);
  const rounding = targetOffset - Math.floor(targetOffset);
  const bottom = Math.max(0, view.scrollDOM.clientHeight / 2 - belowCaret - rounding);
  return { top, bottom };
}

function setPadding(style: CSSStyleDeclaration, property: string, value: number | undefined) {
  // Keep the last measurement when CodeMirror hasn't rendered this end of the document
  if (value === undefined || Math.abs(parseFloat(style.getPropertyValue(property)) - value) < 0.01) {
    return;
  }

  style.setProperty(property, `${value}px`);
}

function centeredScrollTop(view: EditorView, caret: Rect) {
  const scroller = view.scrollDOM;
  const caretCenter = (caret.top + caret.bottom) / 2;
  const offsetInViewport = (caretCenter - scroller.getBoundingClientRect().top) / view.scaleY;
  return scroller.scrollTop + offsetInViewport - scroller.clientHeight / 2;
}
