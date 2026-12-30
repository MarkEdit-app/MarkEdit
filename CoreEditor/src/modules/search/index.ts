// Imagine this entire file as a front-end to the @codemirror/search module
import {
  findNext as findNextCommand,
  findPrevious as findPreviousCommand,
  replaceNext as replaceNextCommand,
  selectNextOccurrence as selectNextOccurrenceCommand,
  SearchCursor,
} from '@codemirror/search';

import { Command } from '@codemirror/view';
import { EditorSelection, SelectionRange } from '@codemirror/state';
import { SearchQuery, openSearchPanel, closeSearchPanel, setSearchQuery, getSearchQuery } from '@codemirror/search';
import { isElementVisible, isPositionVisible, scrollIntoView, scrollSearchMatchToVisible } from '../selection';

import SearchOptions from './options';
import SearchCounterInfo from './counterInfo';
import matchFromQuery from './matchFromQuery';
import rangesFromQuery from './rangesFromQuery';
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
  if (storage.isEnabled === enabled) {
    return;
  }

  if (enabled) {
    openSearchPanel(window.editor);
  } else {
    closeSearchPanel(window.editor);
    clearPreviewSearch();
  }

  storage.isEnabled = enabled;
}

export function updateQuery(options: SearchOptions) {
  storage.options = options;
  setState(true);
  performPreviewSearch(options);

  const editor = window.editor;
  const query = new SearchQuery(options);
  editor.dispatch({
    effects: setSearchQuery.of(query),
  });

  const reselect = (selection: SelectionRange) => {
    if (!storage.hasSelection) {
      editor.dispatch({ selection });
    }
  };

  // Get ranges and refocus if needed
  const ranges = rangesFromQuery(query);
  if (options.refocus) {
    // Try ranges in viewport
    for (const range of ranges) {
      if (isPositionVisible(range.from)) {
        reselect(EditorSelection.range(range.from, range.to));
        return;
      }
    }

    // Failed to get a range in viewport, try harder
    if (storage.hasSelection) {
      const anchor = matchFromQuery(query)?.from ?? (ranges.length > 0 ? ranges[0].from : undefined);
      if (anchor !== undefined) {
        scrollIntoView(anchor, 'center');
      }
    } else {
      const nextFound = findNext(options.search) || findPrevious(options.search);
      if (!nextFound && ranges.length === 0) {
        // Cancel selection when nothing was found
        const cursor = editor.state.selection.main.to;
        reselect(EditorSelection.cursor(cursor));
      }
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

  return {
    numberOfItems: getQueryRanges().length as CodeGen_Int,
    currentIndex: currentMatchIndex() as CodeGen_Int,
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
  if (matches.length === 0 || (index === boundary && getQueryRanges().length > 1)) {
    scrollSearchMatchToVisible();
  }

  // In overlay mode the editor is hidden and the preview is the primary view;
  // sync its current-match indicator to the match the editor just landed on.
  setPreviewSearchMatchIndex();

  return result;
}

function getQueryRanges(query?: SearchQuery) {
  return rangesFromQuery(query ?? getSearchQuery(window.editor.state));
}

function currentMatchIndex() {
  const element = searchMatchElement();
  if (element === null) {
    return -1; // Invalid result of Array.findIndex too
  }

  const position = window.editor.posAtDOM(element);
  const ranges = getQueryRanges();
  return ranges.findIndex(({ from }) => from === position);
}

const storage: {
  isEnabled: boolean;
  hasSelection: boolean;
  options: SearchOptions | undefined;
  normalizerProperties: WeakMap<SearchCursor, Normalizer>;
  customNormalizers: Normalizer[] | undefined;
} = {
  isEnabled: false,
  hasSelection: false,
  options: undefined,
  normalizerProperties: new WeakMap<SearchCursor, Normalizer>(),
  customNormalizers: undefined,
};
