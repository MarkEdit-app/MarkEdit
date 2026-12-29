import { describe, expect, jest, test, beforeEach, afterEach } from '@jest/globals';
import { EditorSelection } from '@codemirror/state';
import { BlockType, EditorView } from '@codemirror/view';
import { Config } from '../src/config';
import { performTextDrop, resetEditor, restoreFocus } from '../src/core';
import { editingState } from '../src/common/store';
import { tryGetEditor } from '../src/common/utils';
import { caretScrollDefaults } from '../src/modules/selection';
import { findScrollAnchor } from '../src/modules/selection/scrollAnchor';
import { undo, redo } from '../src/@vendor/commands/history';
import { notifyBackgroundColor } from '../src/styling/helper';
import normalizeSelection from '../src/modules/selection/normalizeSelection';
import * as styling from '../src/styling/config';

// jsdom does not resolve CSS variables. Native color reporting is outside these
// editor-behavior tests; rendered colors are covered by the WebKit browser tests.
jest.mock('../src/styling/helper', () => ({
  ...jest.requireActual<typeof import('../src/styling/helper')>('../src/styling/helper'),
  notifyBackgroundColor: jest.fn(),
}));

// Minimal config
window.config = {
  theme: 'github-light',
  typewriterMode: false,
  focusMode: false,
  readOnlyMode: false,
  showLineNumbers: false,
  showActiveLineIndicator: false,
  lineWrapping: false,
  autoCharacterPairs: false,
  lineHeight: 1.5,
  fontSize: 14,
  fontFace: { family: 'monospace' },
  invisiblesBehavior: 'never',
  indentBehavior: 'never',
} as Config;

// Keep delayed scroll retries from an old editor out of the next test
beforeEach(() => {
  jest.useFakeTimers({ doNotFake: ['requestAnimationFrame', 'cancelAnimationFrame', 'performance'] });
});

afterEach(() => {
  jest.useRealTimers();
});

describe('native background observation', () => {
  test('updates on appearance and transition completion and cleans up on reset', async () => {
    const appearance = window.matchMedia('(prefers-color-scheme: dark)');
    const add = jest.spyOn(appearance, 'addEventListener');
    const remove = jest.spyOn(appearance, 'removeEventListener');
    const originalMatchMedia = window.matchMedia;
    jest.spyOn(window, 'matchMedia').mockImplementation(query => (
      query === '(prefers-color-scheme: dark)' ? appearance : originalMatchMedia(query)
    ));

    const sheet = document.head.appendChild(document.createElement('style'));
    try {
      await resetEditor('Colors');
      jest.advanceTimersByTime(60);

      const initialCalls = jest.mocked(notifyBackgroundColor).mock.calls.length;
      expect(initialCalls).toBeGreaterThan(0);

      const update = add.mock.calls.at(-1)?.[1];
      if (typeof update !== 'function') {
        throw new Error('Missing appearance listener');
      }

      sheet.textContent = '.cm-editor { background-color: #123456 !important; }';
      update(new Event('change'));
      expect(notifyBackgroundColor).toHaveBeenLastCalledWith('rgb(18, 52, 86)');

      const count = jest.mocked(notifyBackgroundColor).mock.calls.length;
      update(new Event('change'));
      expect(jest.mocked(notifyBackgroundColor).mock.calls).toHaveLength(count);

      const element = window.editor.dom;
      const removeListener = jest.spyOn(element, 'removeEventListener');
      const transition = (type: string, propertyName = 'background-color', pseudoElement = '') => (
        Object.assign(new Event(type, { bubbles: true }), { propertyName, pseudoElement })
      );

      sheet.textContent = '.cm-editor { background-color: #abcdef !important; }';
      window.editor.contentDOM.dispatchEvent(transition('transitionend'));
      element.dispatchEvent(transition('transitionend', 'opacity'));
      element.dispatchEvent(transition('transitionend', 'background-color', '::before'));
      expect(jest.mocked(notifyBackgroundColor).mock.calls).toHaveLength(count);

      element.dispatchEvent(transition('transitionend'));
      expect(notifyBackgroundColor).toHaveBeenLastCalledWith('rgb(171, 205, 239)');
      sheet.textContent = '.cm-editor { background-color: #654321 !important; }';
      element.dispatchEvent(transition('transitioncancel'));
      expect(notifyBackgroundColor).toHaveBeenLastCalledWith('rgb(101, 67, 33)');

      await resetEditor('Reset colors');
      expect(remove).toHaveBeenCalledWith('change', update);
      expect(removeListener).toHaveBeenCalledWith('transitionend', expect.any(Function));
      expect(removeListener).toHaveBeenCalledWith('transitioncancel', expect.any(Function));
    } finally {
      sheet.remove();
      jest.restoreAllMocks();
    }
  });
});

describe('restoreFocus', () => {
  let nestedEditor: EditorView | undefined;

  beforeEach(async () => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
    await resetEditor('Main document', { anchor: 1, head: 4 });
  });

  afterEach(() => {
    jest.restoreAllMocks();
    nestedEditor?.destroy();
    nestedEditor = undefined;
    window.editor.destroy();
    document.body.innerHTML = '';
  });

  test('refocuses the owning editor, including nested editors', () => {
    const editor = window.editor;
    const widget = document.createElement('div');
    widget.contentEditable = 'false';
    editor.contentDOM.appendChild(widget);
    nestedEditor = new EditorView({ doc: 'Table cell', selection: { anchor: 1, head: 3 }, parent: widget });

    for (const owner of [nestedEditor, editor]) {
      owner.focus();
      const focus = jest.spyOn(owner, 'focus');
      const selection = owner.state.selection;
      owner.scrollDOM.scrollTop = 50;
      document.getSelection()?.removeAllRanges();
      document.dispatchEvent(new Event('selectionchange'));

      restoreFocus();
      expect(focus).toHaveBeenCalledTimes(1);
      expect(document.activeElement).toBe(owner.contentDOM);
      expect(owner.state.selection).toEqual(selection);
      expect(owner.scrollDOM.scrollTop).toBe(50);
      expect(document.getSelection()?.toString()).toBe(owner.state.sliceDoc(selection.main.from, selection.main.to));
      focus.mockRestore();
    }
  });

  test('preserves input focus and selection without focusing the editor', () => {
    const input = document.createElement('input');
    input.value = 'Query';
    window.editor.dom.appendChild(input);
    input.focus();
    input.setSelectionRange(1, 3);

    const focus = jest.spyOn(input, 'focus');
    const editorFocus = jest.spyOn(window.editor, 'focus');

    restoreFocus();
    expect(focus).toHaveBeenCalledWith({ preventScroll: true });
    expect(editorFocus).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(input);
    expect([input.selectionStart, input.selectionEnd]).toEqual([1, 3]);
  });
});

describe('Selection clamping logic', () => {
  const doc = 'Hello, World!'; // length = 13

  test('no selection range defaults to cursor at 0', () => {
    const sel = normalizeSelection(doc.length);
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(0);
  });

  test('valid cursor position', () => {
    const sel = normalizeSelection(doc.length, { anchor: 5, head: 5 });
    expect(sel.anchor).toBe(5);
    expect(sel.head).toBe(5);
  });

  test('valid selection range', () => {
    const sel = normalizeSelection(doc.length, { anchor: 0, head: 5 });
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(5);
  });

  test('anchor and head exceeding length are clamped', () => {
    const sel = normalizeSelection(doc.length, { anchor: 100, head: 200 });
    expect(sel.anchor).toBe(doc.length);
    expect(sel.head).toBe(doc.length);
  });

  test('negative values are clamped to 0', () => {
    const sel = normalizeSelection(doc.length, { anchor: -10, head: -5 });
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(0);
  });

  test('mixed out-of-bounds values', () => {
    const sel = normalizeSelection(doc.length, { anchor: -1, head: 100 });
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(doc.length);
  });

  test('empty document with selection range', () => {
    const sel = normalizeSelection(0, { anchor: 5, head: 10 });
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(0);
  });
});

describe('resetEditor selection', () => {
  beforeEach(() => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
  });

  test('configured history beeps only when undo or redo fails', async () => {
    const api = window.nativeModules.api;
    const playSystemBeep = jest.fn();
    window.nativeModules.api = { ...api, playSystemBeep };

    try {
      await resetEditor('Hello, World!');
      expect(undo(window.editor)).toBe(false);
      expect(redo(window.editor)).toBe(false);
      expect(playSystemBeep).toHaveBeenCalledTimes(2);

      window.editor.dispatch({ changes: { from: 0, insert: 'Hi! ' } });
      expect(undo(window.editor)).toBe(true);
      expect(redo(window.editor)).toBe(true);
      expect(playSystemBeep).toHaveBeenCalledTimes(2);
    } finally {
      window.nativeModules.api = api;
    }
  });

  test('a reset without autofocus restores the caret and defers focus until requested', async () => {
    await resetEditor('# One\n# Two', { anchor: 9, head: 9 }, true, false);
    expect(document.activeElement).not.toBe(window.editor.contentDOM);
    expect(window.editor.state.selection.main.head).toBe(9);

    restoreFocus();
    expect(document.activeElement).toBe(window.editor.contentDOM);
    expect(window.editor.state.selection.main.head).toBe(9);

    await resetEditor('Another document');
    expect(document.activeElement).toBe(window.editor.contentDOM);
    window.editor.contentDOM.blur();
    restoreFocus();
    expect(document.activeElement).toBe(document.body);
  });
});

describe('resetEditor caret scrolling', () => {
  beforeEach(() => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
  });

  test.each([
    { anchor: 5, head: 5, expected: { anchor: 5, head: 5 } },
    { anchor: 10, head: 3, expected: { anchor: 10, head: 3 } },
    { anchor: 100, head: 200, expected: { anchor: 13, head: 13 } },
  ])('restores selection and reapplies the caret margin after styling for $anchor -> $head', async ({ anchor, head, expected }) => {
    const scrollIntoView = jest.spyOn(EditorView, 'scrollIntoView');
    const setUp = jest.spyOn(styling, 'setUp');
    const update = jest.spyOn(EditorView.prototype, 'update');

    try {
      await resetEditor('Hello, World!', { anchor, head });
      expect(window.editor.state.selection.main).toMatchObject(expected);
      expect(editingState.hasSelection).toBe(expected.anchor !== expected.head);
      expect(scrollIntoView).toHaveBeenCalledTimes(1);
      expect(scrollIntoView).toHaveBeenCalledWith(expected.head, caretScrollDefaults);
      expect(scrollIntoView.mock.invocationCallOrder[0]).toBeLessThan(setUp.mock.invocationCallOrder[0]);

      const initialScroll = scrollIntoView.mock.results[0].value;
      const scrollUpdate = update.mock.calls.findIndex(([transactions]) =>
        transactions.some(transaction => transaction.effects.some(effect => effect === initialScroll)),
      );

      expect(scrollUpdate).toBeGreaterThanOrEqual(0);
      expect(update.mock.invocationCallOrder[scrollUpdate]).toBeGreaterThan(setUp.mock.invocationCallOrder[0]);
    } finally {
      scrollIntoView.mockRestore();
      setUp.mockRestore();
      update.mockRestore();
    }
  });

  test('preserves the live selection and saved offset on a same-document reset', async () => {
    await resetEditor('Hello, World!', { anchor: 5, head: 5 });
    window.editor.dispatch({ selection: EditorSelection.range(7, 12) });
    window.editor.scrollDOM.scrollTop = 100;
    const scrollIntoView = jest.spyOn(EditorView, 'scrollIntoView');
    const scrollTo = jest.spyOn(HTMLElement.prototype, 'scrollTo');

    try {
      await resetEditor('Hello, World!', undefined, false);
      expect(window.editor.state.selection.main).toMatchObject({ anchor: 7, head: 12 });
      expect(scrollIntoView).not.toHaveBeenCalled();
      expect(scrollTo.mock.calls.map(call => call[0])).toContainEqual({ top: 100, left: 0 });
    } finally {
      scrollIntoView.mockRestore();
      scrollTo.mockRestore();
    }
  });
});

describe('visible-text scroll anchors', () => {
  let view: EditorView;

  afterEach(() => {
    jest.restoreAllMocks();
    view.destroy();
  });

  function setViewport(lines: string[], firstLine = 2, column = 0) {
    view = new EditorView({ doc: lines.join('\n'), parent: document.body });
    view.scrollDOM.scrollTop = 100;

    Object.defineProperty(view.scrollDOM, 'clientHeight', { value: 60 });
    jest.spyOn(view.scrollDOM, 'getBoundingClientRect').mockReturnValue(new DOMRect(0, 0, 500, 60));
    jest.spyOn(view, 'documentTop', 'get').mockReturnValue(0);
    jest.spyOn(view, 'scaleY', 'get').mockReturnValue(1);
    jest.spyOn(view, 'viewportLineBlocks', 'get').mockReturnValue(
      lines.slice(firstLine - 1, firstLine + 2).map((text, index) => {
        const line = view.state.doc.line(firstLine + index);
        return {
          from: line.from, to: line.to, length: text.length,
          top: index * 20 - 3, bottom: index * 20 + 17, height: 20,
          type: BlockType.Text, widget: null, widgetLineBreaks: 0,
        };
      }),
    );

    jest.spyOn(view, 'posAtCoords').mockImplementation(({ y }) =>
      view.state.doc.line(firstLine + Math.floor((y + 3) / 20)).from + column,
    );

    jest.spyOn(view, 'coordsAtPos').mockImplementation(pos => {
      const top = (view.state.doc.lineAt(pos).number - firstLine) * 20 - 3;
      return { top, bottom: top + 20, left: 0, right: 0 };
    });
  }

  const lines = [
    'Introduction before the reading position',
    'The paragraph we are currently reading',
    'Another paragraph that remains visible',
    'The final paragraph in this document',
  ];

  test.each(['\n', '\r\n', '\r'])('maps an insertion and keeps the character and pixel offsets with %j endings', separator => {
    setViewport(lines, 2, 7);
    const updated = ['New material inserted above', ...lines].join(separator);
    expect(findScrollAnchor(view, updated)).toEqual({
      pos: updated.replace(/\r\n?/g, '\n').indexOf(lines[1]) + 7,
      offset: -3,
    });
  });

  test('uses the next surviving visible line when the first is rewritten', () => {
    setViewport(lines);
    const updated = ['New introduction', 'Completely rewritten paragraph', ...lines.slice(2)].join('\n');
    expect(findScrollAnchor(view, updated)).toEqual({ pos: updated.indexOf(lines[2]), offset: 17 });
  });

  test('uses neighboring context to distinguish a repeated line', () => {
    const repeated = [lines[0], lines[1], lines[2], lines[0], lines[1], lines[3]];
    setViewport(repeated, 5);

    const updated = ['Inserted introduction', ...repeated].join('\n');
    expect(findScrollAnchor(view, updated)).toEqual({ pos: updated.lastIndexOf(lines[1]), offset: -3 });
  });

  test('rejects ambiguous matches in either version and entirely replaced text', () => {
    setViewport([...lines, ...lines], 2);
    expect(findScrollAnchor(view, lines.join('\n'))).toBeUndefined();
    expect(findScrollAnchor(view, 'Entirely unrelated replacement')).toBeUndefined();
    expect(findScrollAnchor(view, '')).toBeUndefined();

    view.destroy();
    setViewport(lines);
    expect(findScrollAnchor(view, [...lines, ...lines].join('\n'))).toBeUndefined();
  });

  test('does not anchor blank lines or Markdown punctuation', () => {
    setViewport(['Introduction', '', '---', '```']);
    expect(findScrollAnchor(view, 'Different introduction\n\n---\n```')).toBeUndefined();
  });
});

describe('scrollbar mouse handling', () => {
  test('only cancels direct scrollbar clicks, not clicks inside nested cells', async () => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
    await resetEditor('Hello, World!');

    const scroller = window.editor.scrollDOM;
    Object.defineProperty(scroller, 'clientWidth', { configurable: true, value: 500 });

    const prevented = (target: HTMLElement, clientX: number) => {
      const event = new MouseEvent('mousedown', { bubbles: true, cancelable: true, clientX });
      target.dispatchEvent(event);
      return event.defaultPrevented;
    };

    for (const tag of ['div', 'span']) {
      const cell = scroller.appendChild(document.createElement(tag));
      cell.contentEditable = 'true';
      Object.defineProperty(cell, 'clientWidth', { value: 87 });
      expect(prevented(cell, 326)).toBe(false);
      expect(prevented(cell, 490)).toBe(false);
      cell.remove();
    }

    scroller.dir = 'ltr';
    expect([484, 485, 486].map(x => prevented(scroller, x))).toEqual([false, false, true]);

    scroller.dir = 'rtl';
    expect([14, 15, 16].map(x => prevented(scroller, x))).toEqual([true, false, false]);

    scroller.removeAttribute('dir');
    scroller.style.direction = 'rtl';
    jest.spyOn(scroller, 'getBoundingClientRect').mockReturnValue(new DOMRect(40, 0, 500, 300));
    expect([54, 55, 530].map(x => prevented(scroller, x))).toEqual([true, false, false]);
  });
});

describe('performTextDrop', () => {
  beforeEach(() => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
    window.editor = new EditorView({ doc: 'Hello, World!', parent: document.body });
  });

  // Inject a fake `.cm-dropCursor` element into the editor's scrollDOM so the lookup
  // succeeds, and stub `posAtCoords` to return the desired document position (jsdom
  // doesn't compute layout, so the real method always returns null).
  function fakeDropCursor(pos: number | null) {
    const cursor = document.createElement('div');
    cursor.className = 'cm-dropCursor';
    window.editor.scrollDOM.appendChild(cursor);

    Object.defineProperty(window.editor, 'posAtCoords', {
      configurable: true,
      value: () => pos,
    });
  }

  test('inserts text at the drop cursor position and moves the caret after it', () => {
    fakeDropCursor(7);

    performTextDrop('there ');
    expect(window.editor.state.doc.toString()).toBe('Hello, there World!');
    expect(window.editor.state.selection.main.head).toBe(13);
  });

  test('falls back to replacing the selection when no drop cursor is present', () => {
    window.editor.dispatch({ selection: EditorSelection.range(7, 12) });

    performTextDrop('Earth');
    expect(window.editor.state.doc.toString()).toBe('Hello, Earth!');
  });

  test('falls back when posAtCoords returns null', () => {
    fakeDropCursor(null);
    window.editor.dispatch({ selection: EditorSelection.range(7, 12) });

    performTextDrop('Earth');
    expect(window.editor.state.doc.toString()).toBe('Hello, Earth!');
  });
});

describe('resetEditor documentChanged', () => {
  beforeEach(() => {
    tryGetEditor()?.destroy();
    document.body.innerHTML = '';
  });

  test('same-document reset preserves the live selection across content changes', async () => {
    await resetEditor('Hello, World!');
    window.editor.dispatch({ selection: EditorSelection.range(3, 8) });

    await resetEditor('Hello, MarkEdit!', undefined, false);
    expect(window.editor.state.doc.toString()).toBe('Hello, MarkEdit!');
    const sel = window.editor.state.selection.main;
    expect(sel.anchor).toBe(3);
    expect(sel.head).toBe(8);
  });

  test('same-document reset uses and scrolls to a caller-provided zero selectionRange', async () => {
    await resetEditor('Hello, World!');
    window.editor.dispatch({ selection: EditorSelection.range(3, 8) });
    window.editor.scrollDOM.scrollTop = 100;
    const scrollTo = jest.spyOn(HTMLElement.prototype, 'scrollTo');

    await resetEditor('Hello, World!', { anchor: 0, head: 0 }, false);
    const sel = window.editor.state.selection.main;
    expect(sel.anchor).toBe(0);
    expect(sel.head).toBe(0);
    expect(scrollTo.mock.calls.map(call => call[0])).toContainEqual({ top: 0 });
    scrollTo.mockRestore();
  });

  test('documentChanged=true ignores the live caret and uses provided range', async () => {
    await resetEditor('Hello, World!');
    window.editor.dispatch({ selection: EditorSelection.range(7, 12) });

    await resetEditor('Other content', { anchor: 2, head: 4 }, true);
    const sel = window.editor.state.selection.main;
    expect(sel.anchor).toBe(2);
    expect(sel.head).toBe(4);
  });

  test('restores a selection without changing preferences and clears it by default on reset', async () => {
    window.config.showActiveLineIndicator = true;
    try {
      await resetEditor('Hello, World!', { anchor: 7, head: 12 });
      expect(window.editor.state.selection.main).toMatchObject({ anchor: 7, head: 12 });
      expect(editingState.hasSelection).toBe(true);
      expect(window.config.showActiveLineIndicator).toBe(true);

      await resetEditor('Hello, World!');
      expect(window.editor.state.selection.main).toMatchObject({ anchor: 0, head: 0 });
      expect(editingState.hasSelection).toBe(false);
    } finally {
      window.config.showActiveLineIndicator = false;
    }
  });
});
