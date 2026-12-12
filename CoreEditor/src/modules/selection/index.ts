import { EditorView } from '@codemirror/view';
import { ChangeSpec, EditorSelection, Line, SelectionRange, TransactionSpec } from '@codemirror/state';
import { selectAll as selectAllCommand } from '@codemirror/commands';
import { isComposing } from '../../common/store';
import { focusedEditor, isReleaseMode, tryGetEditor } from '../../common/utils';
import { almostEqual, afterDomUpdate, getClientRect } from '../../common/utils';

import { InvisiblesBehavior } from '../../config';
import { linesWithRange } from '../lines';
import { setInvisiblesBehavior } from '../config';
import { setShowActiveLineIndicator } from '../../styling/config';
import { saveGoBackSelection } from './navigate';

import selectedRanges from './selectedRanges';
import selectWholeLineAt from './selectWholeLineAt';
import searchMatchElement from './searchMatchElement';

type ScrollStrategy = 'nearest' | 'start' | 'end' | 'center';

/**
 * Default scroll strategy that works well for keeping the caret visible.
 */
export const caretScrollDefaults: { y: ScrollStrategy; yMargin: number } = {
  y: 'end',
  yMargin: 55,
};

/**
 * Apply changes to the editor without scrolling the viewport.
 */
export function applyChangesNoScroll(
  changes: ChangeSpec,
  spec: Omit<TransactionSpec, 'changes' | 'effects' | 'scrollIntoView' | 'userEvent'> = {},
) {
  const editor = window.editor;
  const changeSet = editor.state.changes(changes);
  editor.dispatch({
    ...spec,
    changes: changeSet,
    effects: editor.scrollSnapshot().map(changeSet) ?? [],
    userEvent: '@none',
  });
}

/**
 * Reverse ranges for multi-selection to keep indices correct when updating.
 */
export function reversedRanges() {
  return selectedRanges().toReversed();
}

/**
 * Reverse ranges for multi-selection to keep indices correct when updating.
 */
export function reversedLines() {
  const lines: Line[] = [];
  const ranges = selectedRanges();

  for (const { from, to } of ranges) {
    lines.push(...linesWithRange(from, to));
  }

  return lines.reverse();
}

/**
 * Returns the text of selection when we only care about one selection.
 *
 * @returns Text of the main selection
 */
export function selectedMainText(): string {
  const state = window.editor.state;
  const { from, to } = state.selection.main;
  return state.sliceDoc(from, to);
}

export function selectWholeDocument() {
  const editor = focusedEditor();
  if (editor !== null) {
    selectAllCommand(editor);
  }
}

/**
 * Select line based on mouse event, e.g., clicking on gutter number to select the whole line.
 *
 * @param event
 */
export function selectWholeLineIfNeeded(event: MouseEvent) {
  const target = (() => {
    const element = event.target;
    if (element instanceof HTMLElement && element.classList.contains('cm-foldGutter')) {
      return element.parentElement;
    }

    return element;
  })();

  if (!(target instanceof HTMLDivElement) || !target.classList.contains('cm-gutters')) {
    return;
  }

  const gutterElements = [...target.querySelectorAll('.cm-gutterElement')];
  if (!isReleaseMode) {
    console.log(`Found ${gutterElements.length} gutter elements`);
  }

  // For a better experience of selecting multiple lines, ".cm-gutterElement" ignores user interactions,
  // we need to find the actual clicked gutter element manually.
  const actualElement = gutterElements.find(element => {
    const rect = element.getBoundingClientRect();
    if (rect.top < event.clientY && rect.bottom > event.clientY) {
      return element;
    }

    return undefined;
  }) as HTMLElement | undefined;

  if (actualElement !== undefined) {
    selectWholeLineAt(Number(actualElement.textContent));
  }
}

export function getRect(pos: number) {
  const rect = window.editor.coordsAtPos(pos);
  if (rect === null) {
    return undefined;
  }

  return getClientRect(rect);
}

export function gotoLine(lineNumber: number) {
  const editor = window.editor;
  const state = editor.state;
  const pos = state.doc.line(lineNumber).from;

  saveGoBackSelection();
  editor.dispatch({ selection: EditorSelection.cursor(pos) });
  scrollToSelection();
}

/**
 * Make sure caret is visible, with an additional margin to breathe.
 */
export function ensureCaretPosition(strategy: ScrollStrategy = caretScrollDefaults.y) {
  const editor = window.editor;
  const pos = editor.state.selection.main.to;
  const coords = editor.coordsAtPos(pos);
  const margin = caretScrollDefaults.yMargin;

  if (coords === null) {
    scrollIntoView(pos);
  } else if (coords.bottom + margin > editor.dom.clientHeight) {
    scrollToSelection(strategy, margin);
  }

  if (window.config.typewriterMode) {
    scrollToSelection('center');
  }
}

/**
 * Make sure selected search match is visible, with an additional margin to breathe.
 */
export function scrollSearchMatchToVisible(strategy: ScrollStrategy = 'center') {
  const element = searchMatchElement();
  if (element === null) {
    return;
  }

  const pos = window.editor.posAtDOM(element);
  scrollIntoView(pos, strategy);
}

/**
 * Make sure text selection is visible, with an additional margin to breath.
 */
export function scrollToSelection(strategy: ScrollStrategy = 'center', margin = 5) {
  const editor = tryGetEditor();
  if (editor !== null) {
    scrollIntoView(editor.state.selection.main, strategy, margin);
  }
}

export function scrollIntoView(anchor: number | SelectionRange, strategy: ScrollStrategy = 'nearest', margin = 5) {
  const editor = window.editor;
  const currentOffset = editor.scrollDOM.scrollTop;

  const tryToScroll = (strategy: ScrollStrategy) => {
    editor.dispatch({
      effects: EditorView.scrollIntoView(anchor, { y: strategy, yMargin: margin }),
    });
  };

  // Try with the suggested strategy
  tryToScroll(strategy);

  // Retry only outside composition, when the captured selection is not marked text
  afterDomUpdate(() => {
    if (!isComposing() && almostEqual(editor.scrollDOM.scrollTop, currentOffset)) {
      tryToScroll(strategy);
    }
  });
}

export function updateActiveLine(hasSelection: boolean) {
  // Update invisible behavior as selection changed
  const invisiblesBehavior = window.config.invisiblesBehavior;
  if (invisiblesBehavior === InvisiblesBehavior.selection) {
    setInvisiblesBehavior(invisiblesBehavior);
  }

  // Clear active line background when there's selection,
  // it makes the selection easier to read.
  setShowActiveLineIndicator(!hasSelection && window.config.showActiveLineIndicator);

  // Toggling extensions does not trigger an immediate repaint,
  // refresh the focus manually.
  refreshEditFocus();
}

/**
 * Refresh the current focus to force a render pass.
 *
 * Skipped during composition because dispatching a selection aborts it, unless explicitly allowed.
 */
export function refreshEditFocus(allowWhileComposing = false) {
  if (!allowWhileComposing && isComposing()) {
    return;
  }

  const editor = tryGetEditor();
  editor?.dispatch({
    selection: editor.state.selection,
    userEvent: 'select', // Fake a user event
  });
}

export function isElementVisible(element: Element) {
  return isRectVisible(element.getBoundingClientRect());
}

export function isPositionVisible(pos: number) {
  return isRectVisible(window.editor.coordsAtPos(pos));
}

export { selectedLineColumn } from './selectedLineColumn';

function isRectVisible(rect: { top: number; bottom: number } | null) {
  return rect !== null && rect.top >= 0 && rect.bottom <= window.editor.dom.clientHeight;
}
