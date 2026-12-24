import { EditorView } from '@codemirror/view';
import { EditorSelection, EditorState } from '@codemirror/state';
import { extensions } from './extensions';
import { globalState, editingState } from './common/store';
import { tryGetEditor, focusedEditor, almostEqual, afterDomUpdate, getViewportScale, isReleaseMode, isMotionReduced } from './common/utils';

import normalizeSelection from './modules/selection/normalizeSelection';
import replaceSelections from './modules/commands/replaceSelections';

import { resetKeyStates } from './modules/events';
import { setUp, setGutterHovered, applyReducedMotion } from './styling/config';
import { notifyBackgroundColor } from './styling/helper';
import { loadTheme } from './styling/themes';
import { recalculateTextMetrics } from './modules/config';
import { getReadableContent } from './modules/lezer';
import { getLineBreak, normalizeLineBreaks } from './modules/lineEndings';
import { removeFrontMatter } from './modules/frontMatter';
import { selectedMainText, scrollIntoView, caretScrollDefaults } from './modules/selection';
import { selectedLineColumn } from './modules/selection/selectedLineColumn';
import { findScrollAnchor } from './modules/selection/scrollAnchor';
import { markContentClean } from './modules/history';
import { updateTextChecker } from './modules/textChecker';

import { TextEditor } from './api/editor';
import { notifyEditorReady } from './api/methods';

// Work around a WebKit bug, text jiggles back and forth when resizing the window
window.addEventListener('resize', () => tryGetEditor()?.requestMeasure());

// Observe viewport scale changes, i.e., pinch to zoom
window.visualViewport?.addEventListener('resize', () => {
  const viewportScale = getViewportScale();
  if (!almostEqual(viewportScale, storage.viewportScale)) {
    window.nativeModules.core.notifyViewportScaleDidChange();
    storage.viewportScale = viewportScale;
  }
});

type ReadableContent = {
  sourceText: string;
  trimmedText: string;
  paragraphCount: CodeGen_Int;
  commentCount: CodeGen_Int;
};

export interface ReadableContentPair {
  fullText: ReadableContent;
  selection?: ReadableContent;
}

export enum ReplaceGranularity {
  wholeDocument = 'wholeDocument',
  selection = 'selection',
}

/**
 * Reset the editor to the initial state.
 */
export async function resetEditor(
  initialContent: string,
  selectionRange?: { anchor: number; head: number },
  documentChanged: boolean = true,
  focus: boolean = true,
): Promise<boolean> {
  // Preserve surviving visible text,
  // falling back to offsets when no unique anchor exists.
  const previousOffset = (() => {
    if (documentChanged || selectionRange !== undefined) {
      return undefined;
    }

    const editor = tryGetEditor();
    if (editor === null) {
      return undefined;
    }

    const { scrollTop: top, scrollLeft: left } = editor.scrollDOM;
    return { top, left, anchor: findScrollAnchor(editor, initialContent) };
  })();

  // Preserve selection for same-document resets without an explicit range
  if (!documentChanged && selectionRange === undefined) {
    selectionRange = tryGetEditor()?.state.selection.main;
  }

  const lineBreak = getLineBreak(initialContent, window.config.defaultLineBreak);
  const initialDoc = normalizeLineBreaks(initialContent, lineBreak);
  const initialSelection = normalizeSelection(initialDoc.length, selectionRange);
  const selectionRestored = selectionRange !== undefined && (selectionRange.anchor !== 0 || selectionRange.head !== 0);
  const anchor = previousOffset?.anchor;
  const initialScroll = anchor !== undefined
    ? EditorView.scrollIntoView(anchor.pos, { y: 'start', yMargin: anchor.offset })
    : (selectionRestored && previousOffset === undefined)
      ? EditorView.scrollIntoView(initialSelection.head, caretScrollDefaults)
      : undefined;

  // Honest flag, set before the view so extensions don't need an extra reconfigure pass
  editingState.hasSelection = !initialSelection.empty;

  storage.backgroundObserver?.stopObserving();
  tryGetEditor()?.destroy();

  window.editor = new EditorView({
    state: EditorState.create({
      doc: initialDoc,
      selection: initialSelection,
      extensions: extensions({ lineBreak }),
    }),
    parent: document.querySelector('#editor') ?? document.body,
    scrollTo: initialScroll,
  });

  const editor = window.editor;
  storage.deferredFocus = !focus;
  if (focus) {
    editor.focus();
  }

  MarkEdit.editorView = editor;
  (MarkEdit.editorAPI as TextEditor).setView(editor);

  const ensureLineHeight = () => {
    if (tryGetEditor() !== editor) {
      return;
    }

    // coordsAtPos ensures the line number height
    const caretPos = editor.state.selection.main.to;
    const coords = editor.coordsAtPos(caretPos);
    if (!isReleaseMode) {
      console.log('Ensuring line height', coords);
    }
  };

  // Ensure twice, the first one is for initial launch,
  // the latter is for a special case where the window moves to the background during launch.
  ensureLineHeight();
  setTimeout(ensureLineHeight, 1000);

  const contentDOM = editor.contentDOM;
  contentDOM.dataset.language = 'markdown'; // Because of the front-matter wrapper
  contentDOM.addEventListener('blur', handleFocusLost);

  updateTextChecker(contentDOM, {
    spellcheck: true,
    autocorrect: true,
  });

  const scrollDOM = editor.scrollDOM;
  observeContentHeightChanges(scrollDOM);
  fixWebKitWheelIssues(scrollDOM);

  if (previousOffset === undefined && !selectionRestored) {
    // Makes sure the content doesn't have unwanted inset
    scrollIntoView(0, window.config.typewriterMode ? 'center' : undefined);
    // scrollIntoView doesn't work when the app is idle
    scrollDOM.scrollTo({ top: 0 });
  }

  if ('onscrollend' in window) { // [macOS] 26.2
    scrollDOM.addEventListener('scrollend', () => {
      window.nativeModules.core.notifyContentOffsetDidChange();
    });
  } else {
    scrollDOM.addEventListener('scroll', () => {
      if (storage.scrollTimer !== undefined) {
        clearTimeout(storage.scrollTimer);
        storage.scrollTimer = undefined;
      }

      storage.scrollTimer = setTimeout(() => {
        window.nativeModules.core.notifyContentOffsetDidChange();
      }, 100);
    });
  }

  // A brand-new view can never be mid-composition, drop the state left by the old one
  editingState.compositionEnded = true;
  editingState.compositionPosition = undefined;

  // Reconfigure, window.config might have changed
  setUp(window.config, loadTheme(window.config.theme).colors);

  // Reapply the scroll target because styling can change the initial geometry
  if (initialScroll !== undefined) {
    editor.dispatch({ effects: initialScroll });
  }

  if (previousOffset !== undefined) {
    const scrollState = editor.state;
    const restoreScroll = () => {
      if (tryGetEditor() !== editor || editor.state.doc !== scrollState.doc
        || !editor.state.selection.eq(scrollState.selection, true)) {
        return;
      }

      const coords = anchor === undefined ? null : editor.coordsAtPos(anchor.pos);
      const top = coords === null || anchor === undefined
        ? previousOffset.top
        : scrollDOM.scrollTop + (coords.top - scrollDOM.getBoundingClientRect().top) / editor.scaleY - anchor.offset;
      scrollDOM.scrollTo({ top, left: previousOffset.left });
    };

    // Make the restored position available to another reload before the next frame
    restoreScroll();
    if (anchor === undefined) {
      // Anchors are already measured; only raw offsets need a post-layout retry
      const { scrollTop, scrollLeft } = scrollDOM;
      requestAnimationFrame(() => {
        if (scrollDOM.scrollTop === scrollTop && scrollDOM.scrollLeft === scrollLeft) {
          restoreScroll();
        }
      });
    }
  }

  applyReducedMotion(isMotionReduced());
  storage.backgroundObserver = observeBackgroundColorChanges(editor.dom);

  // Recalculate text metrics to update the max height of autocomplete
  requestAnimationFrame(() => recalculateTextMetrics());

  // Notify native with the initial state
  window.nativeModules.core.notifyViewDidUpdate({
    contentEdited: false,
    compositionEnded: true,
    isDirty: false,
    selectedLineColumn: {
      ...selectedLineColumn().getInfo(),
      // Intentionally undefined to avoid saving the selection during reset
      selectionRange: undefined,
    },
  });

  // The content should be initially clean
  markContentClean();

  // For user scripts, notify the editor is ready
  notifyEditorReady(editor);

  // Wait for the first paint: rAF when foregrounded, setTimeout as a fallback when throttled
  await new Promise<void>(resolve => {
    let settled = false;
    const unblockWaiting = () => {
      if (settled) {
        return;
      }

      settled = true;
      resolve();
    };

    requestAnimationFrame(unblockWaiting);
    afterDomUpdate(unblockWaiting);
  });

  return true;
}

export function getEditorState() {
  const editor = focusedEditor() ?? tryGetEditor();
  return {
    hasFocus: editor?.hasFocus ?? false,
    hasSelection: editor?.state.selection.ranges.some(range => !range.empty) ?? false,
  };
}

export function getEditorText() {
  const state = window.editor.state;
  if (state.lineBreak === '\n') {
    return state.doc.toString();
  }

  // It looks like state.doc.toString() always uses LF instead of state.lineBreak
  const lines: string[] = [];
  for (let index = 1; index <= state.doc.lines; ++index) {
    lines.push(state.doc.line(index).text);
  }

  // Re-join with specified line break, might be CRLF for example
  return lines.join(state.lineBreak);
}

export function getReadableContentPair(): ReadableContentPair {
  const getContent = (sourceText: string): ReadableContent => {
    // Remove front matter and parse the content to get paragraphs and comments
    const actualText = removeFrontMatter(sourceText);
    const { trimmedText, paragraphCount, commentCount } = getReadableContent(actualText);

    return {
      sourceText,
      trimmedText,
      paragraphCount: paragraphCount as CodeGen_Int,
      commentCount: commentCount as CodeGen_Int,
    };
  };

  return {
    fullText: getContent(getEditorText()),
    selection: (() => {
      // Get readable content for selection if the selection is not empty.
      const selectedText = selectedMainText();
      return selectedText.length > 0 ? getContent(selectedText) : undefined;
    })(),
  };
}

export function insertText(text: string, from: number, to: number) {
  const editor = window.editor;
  editor.dispatch({
    changes: { from, to, insert: text },
    selection: EditorSelection.cursor(from + text.length),
  });
}

export function replaceText(text: string, granularity: ReplaceGranularity) {
  switch (granularity) {
    case ReplaceGranularity.wholeDocument:
      insertText(text, 0, window.editor.state.doc.length);
      break;
    case ReplaceGranularity.selection:
      replaceSelections(text);
      break;
  }
}

/**
 * Insert text at the current drop cursor position, used by the native file-drop handler.
 */
export function performTextDrop(text: string) {
  const editor = window.editor;
  const cursor = editor.scrollDOM.querySelector('.cm-dropCursor');
  const rect = cursor?.getBoundingClientRect();
  const pos = rect ? editor.posAtCoords({ x: rect.left, y: rect.top + rect.height * 0.5 }) : null;
  editor.contentDOM.dispatchEvent(new DragEvent('dragend'));

  if (pos === null) {
    replaceSelections(text);
  } else {
    insertText(text, pos, pos);
  }
}

export function handleFocusLost() {
  resetKeyStates();
}

export function restoreFocus() {
  const element = document.activeElement;
  if (storage.deferredFocus && element === document.body) {
    // A reset without autofocus may have no focused DOM element to restore.
    tryGetEditor()?.focus();
    return;
  }

  if (!(element instanceof HTMLElement)) {
    return;
  }

  const dom = element.closest('.cm-editor');
  const editor = dom instanceof HTMLElement ? EditorView.findFromDOM(dom) : null;
  if (editor?.contentDOM === element) {
    editor.focus();
  } else {
    element.focus({ preventScroll: true });
  }
}

export function handleMouseExited(_clientX: number, _clientY: number) {
  setGutterHovered(false);
}

export function setHasModalSheet(value: boolean) {
  globalState.hasModalSheet = value;
}

function observeContentHeightChanges(scrollDOM: HTMLElement) {
  const notifyIfChanged = () => {
    const panel = window.editor.dom.querySelector('.cm-panels-bottom');
    const height = panel === null ? 0 : panel.getBoundingClientRect().height;
    if (almostEqual(storage.bottomPanelHeight, height)) {
      return;
    }

    storage.bottomPanelHeight = height;
    window.nativeModules.core.notifyContentHeightDidChange({
      bottomPanelHeight: height,
    });
  };

  const observer = new ResizeObserver(notifyIfChanged);
  observer.observe(scrollDOM);
  notifyIfChanged();
}

function observeBackgroundColorChanges(element: HTMLElement) {
  let backgroundColor = '';
  const update = () => {
    const currentColor = getComputedStyle(element).backgroundColor;
    if (currentColor !== backgroundColor) {
      backgroundColor = currentColor;
      notifyBackgroundColor(currentColor);
    }
  };

  const initialUpdate = setTimeout(update, 50);
  const observer = new MutationObserver(update);
  observer.observe(element, {
    attributes: true,
    attributeFilter: ['class', 'style'],
    subtree: false,
  });

  const appearance = matchMedia('(prefers-color-scheme: dark)');
  appearance.addEventListener('change', update);

  const finishTransition = (event: TransitionEvent) => {
    if (event.target === element && event.pseudoElement === '' && event.propertyName === 'background-color') {
      update();
    }
  };

  element.addEventListener('transitionend', finishTransition);
  element.addEventListener('transitioncancel', finishTransition);

  return {
    stopObserving() {
      clearTimeout(initialUpdate);
      observer.disconnect();
      appearance.removeEventListener('change', update);
      element.removeEventListener('transitionend', finishTransition);
      element.removeEventListener('transitioncancel', finishTransition);
    },
  };
}

function fixWebKitWheelIssues(scrollDOM: HTMLElement) {
  // Fix the vertical scrollbar initially visible for short documents
  scrollDOM.style.overflow = 'hidden';
  setTimeout(() => scrollDOM.style.overflow = 'auto', 300);

  // Dirty fix to a WebKit bug,
  // the vertical scrollbar won't be hidden after the element is scrolled horizontally.
  //
  // This fix doesn't make any sense, it cannot be explained,
  // however, it just works™.
  scrollDOM.addEventListener('wheel', () => { /* no-op */ });

  // Dirty fix to a CodeMirror bug,
  // dragging the scrollbar is super laggy because of unnecessary updates.
  //
  // Better to fix CodeMirror at some point.
  scrollDOM.addEventListener('mousedown', event => {
    // Descendant clicks belong to editor content, not the scrollbar
    if (event.target !== scrollDOM) {
      return;
    }

    const target = event.target as HTMLElement;
    const clientX = event.clientX;
    const clientWidth = target.clientWidth;
    const scrollbarWidth = 15; // Just a random guess, not necessary to be precise

    const shouldPreventDefault = (() => {
      if (target.dir === 'rtl') {
        return clientX < scrollbarWidth;
      } else {
        return clientX > clientWidth - scrollbarWidth;
      }
    })();

    if (shouldPreventDefault) {
      event.preventDefault();
    }
  });
}

const storage: {
  deferredFocus: boolean;
  scrollTimer: ReturnType<typeof setTimeout> | undefined;
  backgroundObserver?: ReturnType<typeof observeBackgroundColorChanges>;
  viewportScale: number;
  bottomPanelHeight: number;
} = {
  deferredFocus: false,
  scrollTimer: undefined,
  viewportScale: 1.0,
  bottomPanelHeight: 0.0,
};
