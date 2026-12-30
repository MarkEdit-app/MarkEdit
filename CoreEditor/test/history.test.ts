import { EditorView } from '@codemirror/view';
import { Transaction } from '@codemirror/state';
import { history, undo, redo } from '../src/@vendor/commands/history';
import { describe, expect, test } from '@jest/globals';
import { getUndoRedoState, markContentClean, isContentDirty } from '../src/modules/history';
import * as editor from './utils/editor';

describe('History module', () => {
  test('reports undo and redo availability together', () => {
    editor.setUp('Hello World', history());
    expect(getUndoRedoState()).toEqual([false, false]);

    editor.setText('Changed...');
    expect(getUndoRedoState()).toEqual([true, false]);

    undo(window.editor);
    expect(getUndoRedoState()).toEqual([false, true]);

    redo(window.editor);
    expect(getUndoRedoState()).toEqual([true, false]);

    editor.insertText('!');
    undo(window.editor);
    expect(getUndoRedoState()).toEqual([true, true]);
  });

  test('test isContentDirty', () => {
    editor.setUp('Hello World', history());
    expect(isContentDirty()).toBeFalsy();

    editor.insertText('\n');
    expect(isContentDirty()).toBeTruthy();

    undo(window.editor);
    expect(isContentDirty()).toBeFalsy();

    markContentClean();
    expect(isContentDirty()).toBeFalsy();

    editor.insertText('\n');
    editor.insertText('\n');
    expect(isContentDirty()).toBeTruthy();

    markContentClean();
    expect(isContentDirty()).toBeFalsy();

    undo(window.editor);
    expect(isContentDirty()).toBeTruthy();

    redo(window.editor);
    expect(isContentDirty()).toBeFalsy();

    undo(window.editor);
    undo(window.editor);
    expect(isContentDirty()).toBeTruthy();
  });

  test('test userEvent for history actions', () => {
    const annotations: (string | undefined) [] = [];
    editor.setUp('Hello World', [history(), EditorView.updateListener.of(update => {
      annotations.push(...update.transactions.map(tr => tr.annotation(Transaction.userEvent)));
    })]);

    editor.insertText('\n');
    editor.insertText('\n');
    undo(window.editor);
    redo(window.editor);

    expect(annotations).toContain('undo');
    expect(annotations).toContain('redo');
  });
});
