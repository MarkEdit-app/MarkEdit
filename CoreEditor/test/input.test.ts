import { afterEach, beforeAll, describe, expect, jest, test } from '@jest/globals';
import { EditorSelection, EditorState } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { filterTransaction, interceptInputs, observeChanges } from '../src/modules/input';
import { startObserving } from '../src/modules/events';
import { startCompletion } from '../src/modules/completion';
import * as completionWords from '../src/modules/completion/words';
import { WebModuleConfigImpl } from '../src/bridge/web/config';
import { editingState } from '../src/common/store';
import wrapBlock from '../src/modules/input/wrapBlock';
import insertCodeBlock from '../src/modules/input/insertCodeBlock';
import * as editor from './utils/editor';

describe('Input module', () => {
  test.each(['*', '`'])('keeps a multiline CRLF selection inside typed %s marks', mark => {
    const text = 'a\r\nb\r\nc';
    editor.setUp(text, EditorState.lineSeparator.of('\r\n'));
    editor.selectAll();
    if (mark === '`') {
      insertCodeBlock(window.editor);
    } else {
      wrapBlock(mark, window.editor);
    }

    const { state } = window.editor;
    expect(state.sliceDoc()).toBe(`${mark}${text}${mark}`);
    expect(state.selection.main).toMatchObject({ from: 1, to: 6 });
  });

  test('test wrapBlock', () => {
    editor.setUp('Hello World');
    editor.selectRange(0, 5);

    wrapBlock('~', window.editor);
    expect(editor.getText()).toBe('~Hello~ World');

    wrapBlock('@', window.editor);
    expect(editor.getText()).toBe('~@Hello@~ World');
  });
});

describe('Native word completion', () => {
  afterEach(() => {
    window.editor.destroy();
    jest.useRealTimers();
    jest.restoreAllMocks();
  });

  function prepare(doc: string) {
    jest.useFakeTimers();
    editor.setUp(doc, interceptInputs());
    editor.selectRange(doc.length, doc.length);
    window.config.completeFromDocument = true;

    const request = jest.fn();
    jest.replaceProperty(window, 'nativeModules', {
      ...window.nativeModules,
      completion: { ...window.nativeModules.completion, requestCompletions: request },
    });

    jest.spyOn(document.documentElement, 'clientWidth', 'get').mockReturnValue(window.innerWidth);
    const coords = jest.spyOn(window.editor, 'coordsAtPos').mockReturnValue({ left: 5, right: 5, top: 10, bottom: 30 });
    return { request, coords };
  }

  test('does no word extraction on open, idle or typing without suggestions', async () => {
    const lookup = jest.spyOn(completionWords, 'documentWords');
    const { request } = prepare('apple a');
    const view = window.editor;
    const pos = view.state.doc.length;
    const insert = () => view.state.update({ changes: { from: pos, insert: 'p' }, selection: { anchor: pos + 1 } });
    for (const handler of view.state.facet(EditorView.inputHandler)) {
      handler(view, pos, pos, 'p', insert);
    }

    view.dispatch(insert());
    await jest.advanceTimersByTimeAsync(2000);
    expect(lookup).not.toHaveBeenCalled();
    expect(request).not.toHaveBeenCalled();
  });

  test('sends just the current line, matching words and prefix geometry, even after an edit on another line', async () => {
    const { request, coords } = prepare('Apple apricot Apple\n😀 ap');
    startCompletion();
    await jest.advanceTimersByTimeAsync(0);
    expect(coords).toHaveBeenCalledWith(23);
    expect(request).toHaveBeenCalledWith({
      anchor: { lineText: '😀 ap', prefix: 'ap', lineOffset: 3, replacementFrom: 23, rect: { x: 5, y: 10, width: 1, height: 20 } },
      words: ['Apple', 'apricot'],
      userInitiated: true,
    });

    window.editor.dispatch({ changes: { from: 0, to: 19, insert: 'apex' } });
    window.config.suggestWhileTyping = true;

    startCompletion({ afterDelay: 300, userInitiated: false });
    await jest.advanceTimersByTimeAsync(299);
    expect(request).toHaveBeenCalledTimes(1);
    await jest.advanceTimersByTimeAsync(1);
    expect(request).toHaveBeenLastCalledWith(expect.objectContaining({ words: ['apex'], userInitiated: false }));

    new WebModuleConfigImpl().setCompleteFromDocument({ enabled: false });
    startCompletion();
    jest.advanceTimersByTime(0);
    expect(request).toHaveBeenLastCalledWith(expect.objectContaining({ words: [] }));
  });

  test('discards a pending lookup if the selection moves while it yields', async () => {
    const { request } = prepare('apple\n'.repeat(100) + 'ap');
    jest.spyOn(performance, 'now').mockReturnValueOnce(0).mockReturnValue(10);
    startCompletion();
    await jest.advanceTimersByTimeAsync(0);
    editor.selectRange(0, 0);
    await jest.advanceTimersByTimeAsync(10);
    expect(request).not.toHaveBeenCalled();
  });

  test('keeps sentence completion after spaces and skips punctuation', () => {
    const { request, coords } = prepare('hello  ');
    startCompletion();
    jest.advanceTimersByTime(0);
    expect(coords).toHaveBeenCalledWith(7);
    expect(request).toHaveBeenCalledWith(expect.objectContaining({
      anchor: expect.objectContaining({ prefix: '', lineOffset: 6, replacementFrom: 7 }),
      words: [],
    }));

    editor.insertText('.');
    editor.selectRange(8, 8);
    startCompletion();
    jest.advanceTimersByTime(0);
    expect(request).toHaveBeenCalledTimes(1);
  });
});

describe('Debounced native content updates', () => {
  afterEach(() => {
    window.editor.destroy();
    jest.useRealTimers();
    jest.restoreAllMocks();
  });

  test.each([0, 1500])('preserves pending edits when selection moves to %i', async anchor => {
    jest.useFakeTimers();
    editor.setUp('a'.repeat(2000), observeChanges());
    const notify = jest.spyOn(window.nativeModules.core, 'notifyViewDidUpdate');
    const cancelCompletion = jest.spyOn(window.nativeModules.completion, 'cancelCompletion');

    window.editor.dispatch({
      changes: { from: 2000, insert: 'b' },
      selection: { anchor: 2001 },
    });

    expect(notify).not.toHaveBeenCalled();
    expect(cancelCompletion).not.toHaveBeenCalled();
    window.editor.dispatch({ selection: { anchor } });

    await jest.advanceTimersByTimeAsync(150);
    expect(notify).toHaveBeenCalledTimes(1);
    expect(notify).toHaveBeenLastCalledWith(expect.objectContaining({ contentEdited: true }));
    expect(cancelCompletion).toHaveBeenCalledTimes(1);

    window.editor.dispatch({ selection: { anchor: 1 } });
    expect(notify).toHaveBeenCalledTimes(2);
    expect(notify).toHaveBeenLastCalledWith(expect.objectContaining({ contentEdited: false }));
    expect(cancelCompletion).toHaveBeenCalledTimes(1);
  });
});

describe('insertCodeBlock (backtick expansion)', () => {
  function type(doc: string, ranges: [number, number][]) {
    editor.setUp(doc, EditorState.allowMultipleSelections.of(true));
    window.editor.dispatch({
      selection: EditorSelection.create(ranges.map(([a, b]) => EditorSelection.range(a, b))),
    });
    insertCodeBlock(window.editor);
    return editor.getText();
  }

  test('expands two backticks and an empty cursor into a block', () => {
    expect(type('``', [[2, 2]])).toBe('```\n\n```');
  });

  test('breaks the block onto its own lines around surrounding text', () => {
    expect(type('foo``', [[5, 5]])).toBe('foo\n```\n\n```');
    expect(type('``bar', [[2, 2]])).toBe('```\n\n```\nbar');
  });

  test('does not expand when the cursor is inside a fenced code block', () => {
    expect(type('```js\n``\n```', [[8, 8]])).toBe('```js\n```\n```');
  });

  test('does not expand when the cursor is inside an existing inline code span', () => {
    expect(type('``x``', [[5, 5]])).toBe('``x```');
  });

  test('inserts a single backtick when fewer than two precede the cursor', () => {
    expect(type('', [[0, 0]])).toBe('`');
    expect(type('`', [[1, 1]])).toBe('``');
  });

  test('wraps a non-empty selection as inline code', () => {
    expect(type('``cd', [[2, 4]])).toBe('```cd`');
    expect(type('hello', [[0, 5]])).toBe('`hello`');
  });

  test('wraps a selection whose head is at the document start (#1543)', () => {
    // Reversed selection: anchor at the end, caret (head) at position 0
    expect(type('hello', [[5, 0]])).toBe('`hello`');
  });

  test('does not expand with multiple cursors, so no backtick is dropped', () => {
    expect(type('``\n``', [[2, 2], [5, 5]])).toBe('```\n```');
  });
});

describe('Composition over-delete clamp', () => {
  afterEach(() => {
    editingState.compositionEnded = true;
    editingState.compositionPosition = undefined;
  });

  function setUpComposing(doc: string, anchor: number) {
    editor.setUp(doc, EditorState.transactionFilter.of(tr => filterTransaction(tr)));
    editingState.compositionEnded = false;
    editingState.compositionPosition = anchor;
  }

  function dispatchCompose(from: number, to: number, insert: string) {
    window.editor.dispatch({
      changes: { from, to, insert },
      selection: EditorSelection.cursor(from + insert.length),
      userEvent: 'input.type.compose',
    });
  }

  test('clamps a change that deletes across the anchor', () => {
    // "**?**" with the caret after the trailing "**"
    setUpComposing('**?**', 5);

    // WebKit over-deletes "?**" (2..5) and inserts "和"
    dispatchCompose(2, 5, '和');

    // Text before the anchor is preserved
    expect(editor.getText()).toBe('**?**和');
    expect(window.editor.state.selection.main.head).toBe(6);
  });

  test('clamps a change entirely before the anchor', () => {
    setUpComposing('**?**', 5);

    // Hypothetical change fully before the anchor (2..4)
    dispatchCompose(2, 4, '和');

    // Collapses to a zero-width insert at the anchor
    expect(editor.getText()).toBe('**?**和');
    expect(window.editor.state.selection.main.head).toBe(6);
  });

  test('leaves a normal forward composition untouched', () => {
    setUpComposing('**?**', 5);

    // Insert at the anchor, not crossing it
    dispatchCompose(5, 5, '和');

    expect(editor.getText()).toBe('**?**和');
  });

  test('does not clamp once composition has ended', () => {
    editor.setUp('**?**', EditorState.transactionFilter.of(tr => filterTransaction(tr)));
    editingState.compositionEnded = true;
    editingState.compositionPosition = 5;

    dispatchCompose(2, 5, '和');

    // Guard inactive: change applies as-is
    expect(editor.getText()).toBe('**和');
  });

  test('does not clamp with a stale anchor beyond the document length', () => {
    // E.g., 'compositionend' was never received before the editor was reset
    setUpComposing('**?**', 100);
    dispatchCompose(2, 5, '和');
    expect(editor.getText()).toBe('**和');
  });

  test('does not clamp non-composition edits', () => {
    setUpComposing('**?**', 5);

    window.editor.dispatch({
      changes: { from: 2, to: 5, insert: '和' },
      userEvent: 'input.type',
    });

    expect(editor.getText()).toBe('**和');
  });
});

describe('Composition events and bottom pinning', () => {
  let nestedEditor: EditorView | undefined;
  beforeAll(startObserving);

  afterEach(() => {
    nestedEditor?.destroy();
    nestedEditor = undefined;
    window.editor.destroy();
    document.body.innerHTML = '';
    jest.useRealTimers();
    jest.restoreAllMocks();

    editingState.wasScrolledToBottom = false;
    editingState.compositionEnded = true;
    editingState.compositionPosition = undefined;
  });

  test.each(['main', 'cell', 'input'])('scrolls composition boundaries only with main-editor focus (%s)', focus => {
    jest.useFakeTimers();
    editor.setUp('Main document');
    window.config.typewriterMode = true;
    editingState.hasSelection = false;
    Object.defineProperty(window.editor.dom, 'clientHeight', { configurable: true, value: 800 });
    jest.spyOn(window.editor, 'coordsAtPos').mockReturnValue({ top: 390, bottom: 410, left: 0, right: 0 });
    let target = window.editor.contentDOM;
    if (focus === 'cell') {
      const widget = document.createElement('div');
      widget.contentEditable = 'false';
      window.editor.contentDOM.appendChild(widget);
      nestedEditor = new EditorView({ doc: 'Cell', parent: widget });
      nestedEditor.focus();
      target = nestedEditor.contentDOM;
    } else if (focus === 'input') {
      const input = document.createElement('input');
      window.editor.dom.appendChild(input);
      input.focus();
      target = input;
    }

    const scroll = jest.spyOn(EditorView, 'scrollIntoView');
    const notify = jest.spyOn(window.nativeModules.core, 'notifyCompositionEnded');
    target.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }));
    expect(scroll).toHaveBeenCalledTimes(focus === 'main' ? 1 : 0);
    expect(editingState.compositionEnded).toBe(false);

    scroll.mockClear();
    target.dispatchEvent(new CompositionEvent('compositionend', { bubbles: true }));
    expect(scroll).toHaveBeenCalledTimes(focus === 'main' ? 1 : 0);
    expect(notify).toHaveBeenCalledTimes(1);
    expect(editingState.compositionEnded).toBe(true);
  });

  // jsdom has no layout, mock the scroll metrics and capture scrollTop writes.
  // A real DOM clamps scrollTop to [0, scrollHeight - clientHeight].
  function mockScroller(scrollHeight = 1000, clientHeight = 100, scrollTop = 0) {
    let top = scrollTop;
    const maxTop = scrollHeight - clientHeight;
    const scrollDOM = window.editor.scrollDOM;
    Object.defineProperty(scrollDOM, 'scrollHeight', { configurable: true, get: () => scrollHeight });
    Object.defineProperty(scrollDOM, 'clientHeight', { configurable: true, get: () => clientHeight });
    Object.defineProperty(scrollDOM, 'scrollTop', { configurable: true, get: () => top, set: (value: number) => { top = Math.max(0, Math.min(value, maxTop)); } });
    return () => top;
  }

  function startComposition(doc: string, anchor = doc.length, head = anchor) {
    editor.setUp(doc);
    editor.selectRange(anchor, head);
    mockScroller(1000, 100, 900);
    window.editor.contentDOM.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }));
  }

  test('enables bottom pinning when composition starts on an empty line', () => {
    startComposition('hello\n');
    expect(editingState.wasScrolledToBottom).toBe(true);
  });

  test.each([
    [6, 11],
    [11, 6],
  ])('enables bottom pinning when a range from %i to %i selects a whole line', (anchor, head) => {
    startComposition('hello\nworld', anchor, head);
    expect(editingState.wasScrolledToBottom).toBe(true);
    expect(editingState.compositionPosition).toBeUndefined();
  });

  test('does not enable bottom pinning when composition starts on a populated line', () => {
    startComposition('hello\nworld', 6);
    expect(editingState.wasScrolledToBottom).toBe(false);
  });

  test('does not enable bottom pinning when a range is within a line', () => {
    startComposition('hello\nworld', 7, 9);
    expect(editingState.wasScrolledToBottom).toBe(false);
  });

  test('does not enable bottom pinning when a range only starts at a line boundary', () => {
    startComposition('hello\nworld', 6, 8);
    expect(editingState.wasScrolledToBottom).toBe(false);
  });

  function compose(insert: string) {
    window.editor.dispatch({
      changes: { from: window.editor.state.doc.length, insert },
      userEvent: 'input.type.compose',
    });
  }

  test('pins to the bottom on a composition commit', () => {
    editor.setUp('hello', observeChanges());
    const readTop = mockScroller();
    editingState.wasScrolledToBottom = true;
    editingState.compositionEnded = true;

    compose('你好');

    expect(readTop()).toBe(900);
    expect(editingState.wasScrolledToBottom).toBe(false);
  });

  test('keeps pinning while composition is ongoing', () => {
    editor.setUp('hello', observeChanges());
    const readTop = mockScroller();
    editingState.wasScrolledToBottom = true;
    editingState.compositionEnded = false;

    compose('ni');

    expect(readTop()).toBe(900);
    // Flag stays set until the composition commits
    expect(editingState.wasScrolledToBottom).toBe(true);
  });

  test('does not pin when not previously at the bottom', () => {
    editor.setUp('hello', observeChanges());
    const readTop = mockScroller();
    editingState.wasScrolledToBottom = false;

    compose('你好');

    expect(readTop()).toBe(0);
  });

  test('does not pin for non-composition edits', () => {
    editor.setUp('hello', observeChanges());
    const readTop = mockScroller();
    editingState.wasScrolledToBottom = true;

    window.editor.dispatch({
      changes: { from: window.editor.state.doc.length, insert: 'x' },
      userEvent: 'input.type',
    });

    expect(readTop()).toBe(0);
    // Flag is untouched by unrelated edits
    expect(editingState.wasScrolledToBottom).toBe(true);
  });
});
