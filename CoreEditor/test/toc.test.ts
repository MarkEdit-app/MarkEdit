import { EditorSelection, EditorState, StateEffect } from '@codemirror/state';
import { describe, expect, test } from '@jest/globals';
import * as editor from './utils/editor';
import * as toc from '../src/modules/toc';

describe('Table of contents module', () => {
  test('document outline uses live text and full parsed heading titles', () => {
    const title = 'A long heading '.repeat(6) + 'searchable tail';
    const text = ['# ' + title, '', '```md', '# Not a heading', '```', '', 'Résumé 📄', '---'].join('\r\n');
    editor.setUp(text);

    const outline = toc.getDocumentOutline();
    expect(outline).toEqual({
      revision: expect.any(String),
      text: window.editor.state.sliceDoc(),
      headings: toc.getTableOfContents(false),
    });

    expect(outline.headings).toMatchObject([
      { title, level: 1, lineNumber: 1 },
      { title: 'Résumé 📄', level: 2, lineNumber: 7 },
    ]);

    expect(toc.getTableOfContents()[0].title).toBe(title.substring(0, 64) + '...');
    window.editor.dispatch({ changes: { from: 0, insert: '\n' } });
    expect(toc.getDocumentOutline().headings.map(heading => heading.lineNumber)).toEqual([2, 8]);
  });

  test('outline text can be reused until text or line endings change', () => {
    editor.setUp('# Plan\r\nBody', EditorState.lineSeparator.of('\r\n'));
    const snapshot = toc.getDocumentOutline();
    expect(snapshot.text).toBe('# Plan\r\nBody');
    expect(toc.getDocumentOutline(snapshot.revision).text).toBeUndefined();

    window.editor.dispatch({ selection: EditorSelection.cursor(2) });
    expect(toc.getDocumentOutline(snapshot.revision).revision).toBe(snapshot.revision);
    expect(toc.getDocumentOutline(snapshot.revision).text).toBeUndefined();

    window.editor.dispatch({ changes: { from: 2, to: 6, insert: 'Next' } });
    const edited = toc.getDocumentOutline(snapshot.revision);
    expect(edited.revision).not.toBe(snapshot.revision);
    expect(edited.text).toBe('# Next\r\nBody');
    expect(toc.getDocumentOutline(edited.revision).text).toBeUndefined();

    window.editor.dispatch({ effects: StateEffect.reconfigure.of(EditorState.lineSeparator.of('\r')) });
    const changedLineEndings = toc.getDocumentOutline(edited.revision);
    expect(changedLineEndings.revision).not.toBe(edited.revision);
    expect(changedLineEndings.text).toBe('# Next\rBody');

    editor.setUp('Replacement document');
    expect(toc.getDocumentOutline(changedLineEndings.revision).text).toBe('Replacement document');
  });

  test('unchanged large documents are omitted from the serialized outline', () => {
    const text = 'body '.repeat(25_000);
    editor.setUp(text);
    const snapshot = toc.getDocumentOutline();
    expect(snapshot.text).toBe(text);

    const outline = toc.getDocumentOutline(snapshot.revision);
    expect(outline.revision).toBe(snapshot.revision);
    expect(outline.text).toBeUndefined();
    expect(JSON.stringify(outline)).not.toContain('"text"');
    expect(JSON.stringify(outline).length).toBeLessThan(128);
  });

  test('lists mixed ATX and Setext headings with trimmed titles', () => {
    editor.setUp('# First\n\n  Title with spaces  \n===================\n\n## Second\n\n- One\n- Two\n\n### Third\n\nSetext\n------');
    expect(toc.getTableOfContents()).toMatchObject([
      { level: 1, title: 'First' },
      { level: 1, title: 'Title with spaces' },
      { level: 2, title: 'Second' },
      { level: 3, title: 'Third' },
      { level: 2, title: 'Setext' },
    ]);
  });

  test('selecting previous section first moves to the current heading', () => {
    const text = '# First\n\nFirst body\n\n# Last\n\nLast body';
    editor.setUp(text);
    window.editor.dispatch({
      selection: EditorSelection.cursor(text.indexOf('Last body')),
    });

    toc.selectPreviousSection();
    expect(window.editor.state.selection.main.head).toBe(text.indexOf('# Last'));

    toc.selectPreviousSection();
    expect(window.editor.state.selection.main.head).toBe(text.indexOf('# First'));
  });
});
