import { afterEach, beforeEach, describe, expect, jest, test } from '@jest/globals';
import { EditorState, StateEffect } from '@codemirror/state';
import { SearchQuery } from '@codemirror/search';
import { WebModuleSearchImpl } from '../src/bridge/web/search';
import { cursorFromQuery } from '../src/modules/search/queryCursor';

import matchFromQuery from '../src/modules/search/matchFromQuery';
import rangesFromQuery from '../src/modules/search/rangesFromQuery';
import searchOccurrences from '../src/modules/search/searchOccurrences';

import * as editor from './utils/editor';
import * as search from '../src/modules/search';

const options = {
  search: 'Hello',
  caseSensitive: false,
  diacriticInsensitive: false,
  wholeWord: false,
  literal: false,
  regexp: false,
  refocus: true,
};

describe('Find panel counters', () => {
  const bridge = new WebModuleSearchImpl();
  const query = (changes: Partial<search.SearchOptions> = {}) => bridge.updateQuery({ options: { ...options, ...changes } });

  beforeEach(() => {
    editor.setUp('Hello hello Hello');
    jest.spyOn(window.editor, 'coordsAtPos').mockReturnValue({ top: 0, bottom: 0, left: 0, right: 0 });
    bridge.updateHasSelection();
  });

  afterEach(() => {
    bridge.setState({ enabled: false });
    delete window.__markeditPreviewSPI__;
    window.editor.destroy();
    jest.restoreAllMocks();
  });

  test('returns the new index and the previous selection state without rescanning on navigation', () => {
    const scans = jest.spyOn(SearchQuery.prototype, 'getCursor');
    expect(query({ refocus: false })).toEqual({ numberOfItems: 3, currentIndex: -1 });
    expect(bridge.findNext(options)).toEqual({ hadSelectedMatch: false, counter: { numberOfItems: 3, currentIndex: 0 } });
    expect(bridge.findPrevious(options)).toEqual({ hadSelectedMatch: true, counter: { numberOfItems: 3, currentIndex: 2 } });
    expect(scans).toHaveBeenCalledTimes(1);
  });

  test('counts only an exact selection even when the match is not rendered', () => {
    query({ refocus: false });
    editor.selectRange(17, 12);
    window.editor.dom.remove();
    expect(bridge.getCounterInfo()).toEqual({ numberOfItems: 3, currentIndex: 2 });
    editor.selectRange(12, 14);
    expect(bridge.getCounterInfo().currentIndex).toBe(-1);
    editor.selectRange(12, 12);
    expect(bridge.getCounterInfo().currentIndex).toBe(-1);
  });

  test('recounts after edits, option changes and invalid patterns', () => {
    expect(query()).toEqual({ numberOfItems: 3, currentIndex: 0 });
    editor.insertText(' Hello');
    expect(bridge.getCounterInfo().numberOfItems).toBe(4);
    expect(query({ caseSensitive: true }).numberOfItems).toBe(3);
    expect(query({ search: '[', regexp: true })).toEqual({ numberOfItems: 0, currentIndex: -1 });
    expect(query({ search: '' }).numberOfItems).toBe(0);
  });

  test('rechecks whole-word boundaries when the selection moves to another language', () => {
    editor.setText('Hello-x Hello');
    const wordChars = EditorState.languageData.of((_state, pos) => pos === 0 ? [] : [{ wordChars: '-' }]);
    window.editor.dispatch({ effects: StateEffect.appendConfig.of(wordChars) });
    expect(query({ wholeWord: true, refocus: false }).numberOfItems).toBe(2);
    editor.selectRange(1, 1);
    expect(bridge.getCounterInfo().numberOfItems).toBe(1);
  });

  test('keeps an existing selection and uses preview counts after synchronizing navigation', () => {
    editor.selectRange(5, 6);
    bridge.updateHasSelection();
    let index = 0;
    window.__markeditPreviewSPI__ = {
      performSearch: jest.fn(),
      clearSearch: jest.fn(),
      setSearchMatchIndex: value => { index = value; },
      searchCounterInfo: () => ({ numberOfItems: 2 as CodeGen_Int, currentIndex: index as CodeGen_Int }),
    };
    expect(query()).toEqual({ numberOfItems: 2, currentIndex: 0 });
    expect(window.editor.state.selection.main).toMatchObject({ from: 5, to: 6 });
    expect(bridge.findNext(options).counter).toEqual({ numberOfItems: 2, currentIndex: 1 });
  });
});

describe('Search module', () => {
  test('test cursorFromQuery', () => {
    editor.setUp('Hello Hello');
    search.setState(true);

    const cursor = cursorFromQuery(new SearchQuery(options));
    expect(typeof cursor?.matchAll).toBe('function');
    expect(typeof cursor?.getReplacement).toBe('function');
    expect(typeof cursor?.prevMatch).toBe('function');
    expect(typeof cursor?.nextMatch).toBe('function');
  });

  test('matchFromQuery', () => {
    editor.setUp('**Hello** Hello');
    search.setState(true);

    const query = new SearchQuery(options);
    const match = matchFromQuery(query);
    expect(match?.from).toBe(2);
    expect(match?.to).toBe(7);
  });

  test('test rangesFromQuery', () => {
    editor.setUp('Hello Hello');
    search.setState(true);

    const query = new SearchQuery(options);
    expect(rangesFromQuery(query).length).toBe(2);
  });

  test('test searchOccurrences', () => {
    expect(searchOccurrences('Hello, Hello, hello', 'Hello').length).toBe(2);
    expect(searchOccurrences('Hello, Hello, hello', 'hello').length).toBe(1);
  });

  test.each(['\r\n', '\r'])('selects multiline occurrences at editor offsets with %j endings', lineBreak => {
    editor.setUp(['A', 'B', 'A', 'B'].join(lineBreak), [
      EditorState.lineSeparator.of(lineBreak),
      EditorState.allowMultipleSelections.of(true),
    ]);

    editor.selectRange(0, 3);
    search.selectAllOccurrences();
    expect(window.editor.state.selection.ranges).toMatchObject([{ from: 0, to: 3 }, { from: 4, to: 7 }]);
  });
});
