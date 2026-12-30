import { afterEach, describe, expect, jest, test } from '@jest/globals';
import { EditorSelection, EditorState } from '@codemirror/state';
import { EditorView, keymap } from '@codemirror/view';
import { defaultKeymap, history, undo } from '@codemirror/commands';
import { tokenizerKeymap, wordSelection } from '../src/modules/tokenizer';
import { completionWord, documentWords } from '../src/modules/completion/words';
import * as editor from './utils/editor';

function optionKey(key: string, shift = false) {
  const binding = tokenizerKeymap.find(item => item.mac === `Alt-${key}`);
  const command = shift ? binding?.shift : binding?.run;
  return command?.(window.editor);
}

// Use the macOS bindings even when jsdom reports another platform
const macKeymap = keymap.of([...tokenizerKeymap, ...defaultKeymap].map(binding => ({
  ...binding, key: binding.mac ?? binding.key,
})));

function pressOption(key: string, shiftKey = false) {
  window.editor.contentDOM.dispatchEvent(new KeyboardEvent('keydown', { key, altKey: true, shiftKey, bubbles: true }));
}

describe('Completion words', () => {
  afterEach(() => {
    window.editor.destroy();
  });

  test('uses the same word boundaries for document candidates and replacements', () => {
    editor.setUp('我喜欢苹果 foo_bar file.md 12.34 👋');
    const line = window.editor.state.doc.line(1);
    for (const word of ['苹果', 'bar', 'md', '12.34', '👋']) {
      const start = line.text.indexOf(word);
      expect(completionWord(line, start + word.length)).toEqual({ prefix: word, lineOffset: start, replacementFrom: start });
    }

    expect(documentWords(window.editor, line, '苹')).toEqual(['苹果']);
    expect(documentWords(window.editor, line, 'b')).toEqual(['bar']);
  });

  test('deduplicates canonical equivalents and excludes the exact prefix without dropping case variants', () => {
    editor.setUp('École E\u0301cole école été é É');
    expect(documentWords(window.editor, window.editor.state.doc.line(1), 'e\u0301')).toEqual(['École', 'école', 'été', 'É']);
  });

  test('ignores case without matching a partial case expansion or a dotless i', () => {
    editor.setUp('ßeta ẞeta Straße ıhlamur Ice Index');
    const line = window.editor.state.doc.line(1);
    expect(documentWords(window.editor, line, 's')).toEqual(['Straße']);
    expect(documentWords(window.editor, line, 'i')).toEqual(['Ice', 'Index']);
    expect(documentWords(window.editor, line, 'ß')).toEqual(['ßeta', 'ẞeta']);
    expect(documentWords(window.editor, line, 'ẞ')).toEqual(['ßeta', 'ẞeta']);
  });

  test('keeps the first panel of unique matches in document order as the prefix changes', () => {
    const words = Array.from({ length: 30 }, (_, i) => `apple${i}`);
    editor.setUp(['apple0', ...words, 'apricot'].join('\n'));
    const line = window.editor.state.doc.line(3);
    expect(documentWords(window.editor, line, 'ap')).toEqual(words.slice(0, 25));
    expect(documentWords(window.editor, line, 'apr')).toEqual(['apricot']);
  });
});

describe('Word tokenization', () => {
  afterEach(() => {
    window.editor.destroy();
  });

  test('selects on mouse down and extends by whole words through an empty line', () => {
    const prefix = '😀\n';
    const text = prefix + '我能吞下玻璃而不伤身体\n\n苹果香蕉葡萄';
    editor.setUp(text, wordSelection);

    const view = window.editor;
    const from = text.indexOf('玻璃');
    const hit = jest.spyOn(view, 'posAndSideAtCoords').mockReturnValue({ pos: from + 2, assoc: -1 });
    view.contentDOM.dispatchEvent(new MouseEvent('mousedown', { detail: 2, buttons: 1, bubbles: true }));
    expect(view.state.selection.main).toMatchObject({ from, to: from + 2 });

    const drag = (pos: number) => {
      hit.mockReturnValue({ pos, assoc: 1 });
      document.dispatchEvent(new MouseEvent('mousemove', { buttons: 1 }));
    };

    drag(prefix.length);
    expect(view.state.selection.main).toMatchObject({ anchor: from + 2, head: prefix.length });
    drag(text.indexOf('\n\n') + 1);
    expect(view.state.selection.main).toMatchObject({ anchor: from, head: text.indexOf('\n\n') + 1 });
    drag(text.indexOf('香蕉'));
    document.dispatchEvent(new MouseEvent('mouseup'));
    expect(view.state.selection.main).toMatchObject({ anchor: from, head: text.indexOf('葡萄') });
  });

  test('adds a word to existing selections and leaves ASCII clicks to CodeMirror', () => {
    editor.setUp('hello 苹果香蕉', [wordSelection, EditorState.allowMultipleSelections.of(true)]);
    const view = window.editor;
    editor.selectRange(0, 5);

    const style = view.state.facet(EditorView.mouseSelectionStyle)[0];
    const event = new MouseEvent('mousedown', { detail: 2 });
    const hit = jest.spyOn(view, 'posAndSideAtCoords').mockReturnValue({ pos: 2, assoc: 1 });
    expect(style(view, event)).toBeNull();
    hit.mockReturnValue({ pos: 8, assoc: 1 });

    const gesture = style(view, event);
    expect(gesture?.get(event, false, true).ranges).toMatchObject([{ from: 0, to: 5 }, { from: 8, to: 10 }]);
    expect(gesture?.get(event, true, false).main).toMatchObject({ anchor: 0, head: 10 });
  });

  test('moves and extends from the head using UTF-16 document offsets', () => {
    const prefix = 'First line\n😀 ';
    editor.setUp(prefix + '苹果香蕉葡萄');
    const start = prefix.length;

    editor.selectRange(start, start);
    expect(optionKey('ArrowRight')).toBe(true);
    expect(window.editor.state.selection.main.head).toBe(start + 2);
    optionKey('ArrowRight', true);
    optionKey('ArrowRight', true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: start + 2, head: start + 6 });
    optionKey('ArrowLeft', true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: start + 2, head: start + 4 });
    optionKey('ArrowLeft');
    expect(window.editor.state.selection.main.head).toBe(start + 2);
  });

  test('extends a double-clicked Japanese word from its opposite edge', () => {
    editor.setUp('今日はいい天気ですね。', wordSelection);
    jest.spyOn(window.editor, 'posAndSideAtCoords').mockReturnValue({ pos: 6, assoc: 1 });
    window.editor.contentDOM.dispatchEvent(new MouseEvent('mousedown', { detail: 2, buttons: 1, bubbles: true }));
    document.dispatchEvent(new MouseEvent('mouseup'));
    expect(window.editor.state.selection.main).toMatchObject({ from: 5, to: 7 });
    expect(optionKey('ArrowLeft', true)).toBe(true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: 7, head: 3 });
  });

  test('moves and extends across whitespace by just one word in either direction', () => {
    editor.setUp('苹果 香蕉葡萄', macKeymap);
    pressOption('ArrowRight', true);
    pressOption('ArrowRight', true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: 0, head: 5 });
    editor.selectRange(2, 2);
    pressOption('ArrowRight');
    expect(window.editor.state.selection.main.head).toBe(5);

    editor.setText('苹果香蕉  葡萄');
    editor.selectRange(6, 6);
    pressOption('ArrowLeft', true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: 6, head: 2 });
    editor.selectRange(6, 6);
    pressOption('ArrowLeft');
    expect(window.editor.state.selection.main.head).toBe(2);
  });

  test('deletes whitespace and one adjacent word without deleting the rest of the phrase', () => {
    editor.setUp('苹果 香蕉葡萄', macKeymap);
    editor.selectRange(2, 2);
    pressOption('Delete');
    expect(editor.getText()).toBe('苹果葡萄');

    editor.setText('苹果香蕉 葡萄');
    editor.selectRange(5, 5);
    pressOption('Backspace');
    expect(editor.getText()).toBe('苹果葡萄');
  });

  test('stops at the far edge of ASCII embedded between CJK words', () => {
    editor.setUp('苹果abc香蕉葡萄', macKeymap);
    editor.selectRange(2, 2);
    pressOption('ArrowRight', true);
    expect(window.editor.state.selection.main).toMatchObject({ anchor: 2, head: 5 });
    editor.selectRange(5, 5);
    pressOption('Backspace');
    expect(editor.getText()).toBe('苹果香蕉葡萄');
  });

  test('deletes one segment in either direction without splitting emoji or consuming adjacent words', () => {
    const family = '👨‍👩‍👧‍👦';
    const text = `苹果${family}，香蕉葡萄`;
    editor.setUp(text, history());
    editor.selectRange(2, 2);
    expect(optionKey('Delete')).toBe(true);
    expect(editor.getText()).toBe('苹果，香蕉葡萄');
    expect(window.editor.state.selection.main.head).toBe(2);
    expect(undo(window.editor)).toBe(true);
    expect(editor.getText()).toBe(text);

    const pos = text.indexOf('香蕉');
    editor.selectRange(pos, pos);
    optionKey('Delete');
    expect(editor.getText()).toBe(`苹果${family}，葡萄`);
    optionKey('Backspace');
    expect(editor.getText()).toBe(`苹果${family}葡萄`);
    optionKey('Backspace');
    expect(editor.getText()).toBe('苹果葡萄');
    expect(window.editor.state.selection.main.head).toBe(2);
  });

  test('defers movement and selection across RTL text within a mixed word to CodeMirror', () => {
    const prefix = 'First line\n';
    const word = 'abcשלוםdef';
    editor.setUp(prefix + word);

    editor.selectRange(prefix.length, prefix.length);
    expect(optionKey('ArrowRight')).toBe(false);
    expect(optionKey('ArrowRight', true)).toBe(false);

    const end = prefix.length + word.length;
    editor.selectRange(end, end);
    expect(optionKey('ArrowLeft')).toBe(false);
    expect(optionKey('ArrowLeft', true)).toBe(false);
  });

  test('defers ASCII, line edges, RTL movement, selected text deletion and multiple carets to CodeMirror', () => {
    const text = 'hello\n苹果香蕉 שלום中文';
    editor.setUp(text, EditorState.allowMultipleSelections.of(true));
    expect(optionKey('ArrowRight')).toBe(false);
    editor.selectRange(6, 6);
    expect(optionKey('Backspace')).toBe(false);

    for (const pos of [text.indexOf('שלום'), text.indexOf('שלום') + 2, text.indexOf('中文')]) {
      editor.selectRange(pos, pos);
      expect(optionKey('ArrowLeft')).toBe(false);
      expect(optionKey('ArrowRight', true)).toBe(false);
    }

    editor.selectRange(6, 8);
    expect(optionKey('Delete')).toBe(false);
    window.editor.dispatch({ selection: EditorSelection.create([EditorSelection.cursor(6), EditorSelection.cursor(8)]) });
    expect(optionKey('ArrowRight')).toBe(false);
    expect(optionKey('Delete')).toBe(false);
    expect(editor.getText()).toBe(text);
  });
});
