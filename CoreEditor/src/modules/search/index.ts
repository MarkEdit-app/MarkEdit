// Imagine this entire file as a front-end to the @codemirror/search module
import {
  findNext as findNextCommand,
  findPrevious as findPreviousCommand,
  replaceNext as replaceNextCommand,
  selectNextOccurrence as selectNextOccurrenceCommand,
  SearchCursor,
} from '@codemirror/search';

import { Command, EditorView } from '@codemirror/view';
import { EditorSelection, Text } from '@codemirror/state';
import { SearchQuery, openSearchPanel, closeSearchPanel, searchPanelOpen, setSearchQuery, getSearchQuery } from '@codemirror/search';
import { isElementVisible, isPositionVisible, scrollIntoView, scrollSearchMatchToVisible } from '../selection';

import SearchOptions from './options';
import SearchCounterInfo from './counterInfo';
import matchFromQuery from './matchFromQuery';
import searchOccurrences from './searchOccurrences';
import hasSelection from '../selection/hasSelection';
import searchMatchElement from '../selection/searchMatchElement';
import selectWithRanges from '../selection/selectWithRanges';

// Search operations
import {
  SearchOperation,
  performReplaceAll,
  performReplaceAllInSelection,
  performSelectAll,
  performSelectAllInSelection,
} from './operations';

import {
  performPreviewSearch,
  setPreviewSearchMatchIndex,
  clearPreviewSearch,
  previewSearchCounterInfo,
} from './previewSearch';

type Normalizer = (x: string) => string;
const normalizeDiacritics: Normalizer = x => x.normalize('NFD').replace(/\p{Diacritic}/gu, '');

// We use the default search panel (in a hidden way),
// it doesn't have an option to customize the normalize function.
//
// Here we overwrite it leveraging its property name.
Object.defineProperty(SearchCursor.prototype, 'normalize', {
  get(this: SearchCursor): Normalizer {
    return storage.normalizerProperties.get(this) ?? (x => x);
  },
  set(this: SearchCursor, normalize: Normalizer) {
    storage.normalizerProperties.set(this, x => {
      let result = normalize(x);
      if (storage.options?.diacriticInsensitive ?? false) {
        result = normalizeDiacritics(result);
      }

      // Initialize custom normalizers from the config, runs only once
      if (storage.customNormalizers === undefined && window.config.searchNormalizers !== undefined) {
        const entries = Object.entries(window.config.searchNormalizers);
        storage.customNormalizers = entries.map(([pattern, replacement]) => {
          const regex = new RegExp(pattern, 'g');
          return (x: string) => x.replace(regex, replacement);
        });
      }

      storage.customNormalizers?.forEach(normalize => {
        result = normalize(result);
      });

      return result;
    });
  },
});

export function setState(enabled: boolean) {
  if (enabled) {
    if (!searchPanelOpen(window.editor.state)) {
      openSearchPanel(window.editor);
    }
  } else {
    closeSearchPanel(window.editor);
    clearSearchCache(window.editor);
    clearPreviewSearch();
  }
}

export function updateQuery(options: SearchOptions) {
  storage.options = options;
  setState(true);
  performPreviewSearch(options);

  const editor = window.editor;
  clearSearchCache(editor);

  const query = new SearchQuery(options);
  editor.dispatch({
    effects: setSearchQuery.of(query),
  });

  if (!options.refocus || !query.valid) {
    return;
  }

  const offsets = getMatchOffsets();
  for (let index = 0; index < offsets.length; index += 2) {
    if (isPositionVisible(offsets[index])) {
      if (!storage.hasSelection) {
        editor.dispatch({ selection: EditorSelection.range(offsets[index], offsets[index + 1]) });
      }

      return;
    }
  }

  // No match in the viewport,
  // preserve an existing selection while scrolling.
  if (storage.hasSelection) {
    const anchor = matchFromQuery(query)?.from ?? offsets.at(0);
    if (anchor !== undefined) {
      scrollIntoView(anchor, 'center');
    }
  } else {
    const nextFound = findNext(options.search) || findPrevious(options.search);
    if (!nextFound && offsets.length === 0) {
      editor.dispatch({
        selection: EditorSelection.cursor(editor.state.selection.main.to),
      });
    }
  }
}

export function updateHasSelection() {
  storage.hasSelection = hasSelection();
}

export function findNext(term: string) {
  return performFindCommand(findNextCommand, term, 'forward');
}

export function findPrevious(term: string) {
  return performFindCommand(findPreviousCommand, term, 'backward');
}

export function replaceNext() {
  replaceNextCommand(window.editor);
  scrollSearchMatchToVisible();
}

export function replaceAll() {
  performReplaceAll();
  scrollSearchMatchToVisible();
}

export function selectAllOccurrences() {
  const { doc, selection } = window.editor.state;
  const { from, to, empty } = selection.main;

  // Keep both search strings in CodeMirror coordinates, where every line break counts as one
  if (!empty) {
    const text = doc.toString();
    selectWithRanges(searchOccurrences(text, text.slice(from, to)));
  }
}

export function selectNextOccurrence() {
  const editor = window.editor;
  const oldRanges = editor.state.selection.ranges;
  const foundNext = selectNextOccurrenceCommand(editor);

  const newRanges = editor.state.selection.ranges;
  newRanges.forEach(range => {
    if (!oldRanges.includes(range)) {
      scrollIntoView(range, 'center');
    }
  });

  return foundNext;
}

export function searchCounterInfo(): SearchCounterInfo {
  // In overlay mode, preview search counter info is used instead
  const previewInfo = previewSearchCounterInfo();
  if (previewInfo !== undefined) {
    return {
      numberOfItems: previewInfo.numberOfItems as CodeGen_Int,
      currentIndex: previewInfo.currentIndex as CodeGen_Int,
    };
  }

  const offsets = getMatchOffsets();
  const { from, to } = window.editor.state.selection.main;
  return {
    numberOfItems: (offsets.length / 2) as CodeGen_Int,
    currentIndex: matchIndex(offsets, from, to) as CodeGen_Int,
  };
}

export function hasVisibleSelectedMatch() {
  const element = searchMatchElement();
  return element !== null && isElementVisible(element);
}

export function performOperation(operation: SearchOperation) {
  const options: SearchOptions = storage.options ?? {
    search: '',
    caseSensitive: false,
    diacriticInsensitive: false,
    wholeWord: false,
    literal: false,
    regexp: false,
    refocus: false,
  };

  switch (operation) {
    case SearchOperation.selectAll:
      performSelectAll();
      break;
    case SearchOperation.selectAllInSelection:
      performSelectAllInSelection(options);
      break;
    case SearchOperation.replaceAll:
      performReplaceAll();
      break;
    case SearchOperation.replaceAllInSelection:
      performReplaceAllInSelection(options);
      break;
  }

  scrollSearchMatchToVisible();
}

export type { SearchOperation, SearchOptions, SearchCounterInfo };

function prepareNavigation(search: string) {
  if (storage.options === undefined) {
    return;
  }

  setState(true);
  const current = getSearchQuery(window.editor.state);
  if (current.search === search && current === matchCache.get(window.editor)?.query) {
    return;
  }

  storage.options.search = search;
  const query = new SearchQuery(storage.options);
  window.editor.dispatch({ effects: setSearchQuery.of(query) });
}

function performFindCommand(command: Command, term: string, direction: 'forward' | 'backward') {
  prepareNavigation(term);
  const matches = [...document.querySelectorAll('.cm-searchMatch')].filter(node => isElementVisible(node));
  const index = matches.findIndex(node => node.classList.contains('cm-searchMatch-selected'));
  const boundary = direction === 'backward' ? 0 : (matches.length - 1);
  const result = command(window.editor);

  // We need to scroll when we don't have a visible match, or the next/previous one is not visible
  const offsets = getMatchOffsets();
  if (matches.length === 0 || (index === boundary && offsets.length > 2)) {
    scrollSearchMatchToVisible();
  }

  // In overlay mode the editor is hidden and the preview is the primary view;
  // sync its current-match indicator to the match the editor just landed on.
  setPreviewSearchMatchIndex(matchIndex(offsets, window.editor.state.selection.main.from));
  return result;
}

// Keep only the active query's matches, not one copy per undo state
const matchCache = new WeakMap<EditorView, {
  doc: Text;
  query: SearchQuery;
  wordChars?: string;
  offsets: Uint32Array;
}>();

export function clearSearchCache(editor: EditorView) {
  matchCache.delete(editor);
}

function getMatchOffsets() {
  const editor = window.editor;
  const { state } = editor;
  const query = getSearchQuery(state);
  if (!query.valid) {
    return new Uint32Array();
  }

  // CodeMirror uses the language at the selection head for whole-word boundaries
  const wordChars = query.wholeWord ? state.languageDataAt<string>('wordChars', state.selection.main.head)[0] : undefined;
  const cacheable = query.test === undefined && searchPanelOpen(state);
  const cached = cacheable ? matchCache.get(editor) : undefined;
  if (cached?.doc === state.doc && cached.query === query && cached.wordChars === wordChars) {
    return cached.offsets;
  }

  // Store ordered [from, to] pairs instead of retaining a SelectionRange per match.
  const positions: number[] = [];
  const cursor = query.getCursor(state);
  for (let match = cursor.next(); match.done !== true; match = cursor.next()) {
    positions.push(match.value.from, match.value.to);
  }

  const offsets = new Uint32Array(positions);
  if (cacheable) {
    matchCache.set(editor, { doc: state.doc, query, wordChars, offsets });
  }

  return offsets;
}

function matchIndex(offsets: Uint32Array, from: number, to?: number) {
  let low = 0;
  let high = offsets.length / 2;

  while (low < high) {
    const mid = Math.floor((low + high) / 2);
    const start = offsets[mid * 2];
    if (start < from) {
      low = mid + 1;
    } else if (start > from) {
      high = mid;
    } else {
      return to === undefined || offsets[mid * 2 + 1] === to ? mid : -1;
    }
  }

  return -1;
}

const storage: {
  hasSelection: boolean;
  options: SearchOptions | undefined;
  normalizerProperties: WeakMap<SearchCursor, Normalizer>;
  customNormalizers: Normalizer[] | undefined;
} = {
  hasSelection: false,
  options: undefined,
  normalizerProperties: new WeakMap<SearchCursor, Normalizer>(),
  customNormalizers: undefined,
};
