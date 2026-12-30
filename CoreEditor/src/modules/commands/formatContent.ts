import { ChangeSpec, Transaction } from '@codemirror/state';
import { completionStatus } from '@codemirror/autocomplete';
import { isComposing } from '../../common/store';
import { applyChangesNoScroll } from '../selection';
import { deferredFormatting } from '../input/contentUpdates';

/**
 * Format the content, usually gets called when saving files.
 * Background requests deferred for completion resume through the editor's idle updates.
 *
 * @param insertFinalNewline Whether to insert newline at end of file
 * @param trimTrailingWhitespace Whether to remove trailing whitespaces
 * @param userInitiated Whether the action is explicitly triggered by the user
 */
export default function formatContent(
  insertFinalNewline: boolean,
  trimTrailingWhitespace: boolean,
  userInitiated: boolean,
) {
  // Editing the document during a composition breaks the composing text
  if (isComposing()) {
    return false;
  }

  const editor = window.editor;
  // Background edits can dismiss completion, including requests that are still pending
  if (!userInitiated && completionStatus(editor.state) !== null) {
    deferredFormatting.add(editor);
    return false;
  }

  deferredFormatting.delete(editor);
  const state = editor.state;
  const apply = (changes: ChangeSpec) => {
    applyChangesNoScroll(changes, {
      annotations: Transaction.addToHistory.of(userInitiated),
    });
  };

  if (insertFinalNewline) {
    const lastLine = state.doc.line(state.doc.lines);
    if (lastLine.length > 0 && !lastLine.text.endsWith(state.lineBreak)) {
      // After changing line endings,
      // the new separator may occur literally in the last line.
      apply({
        insert: state.lineBreak,
        from: state.doc.length,
      });
    }
  }

  // Whether formatting operations are all taken
  let isCompleted = true;

  if (trimTrailingWhitespace) {
    // We need to update reversely to avoid index shift
    for (let index = state.doc.lines; index >= 1; --index) {
      const line = state.doc.line(index);
      const match = /\s+$/.exec(line.text);
      if (match === null) {
        continue;
      }

      // Keep literal line breaks, including a final newline recognized above
      const lineBreaks = match[0].replace(/[^\r\n]+/g, '');
      if (lineBreaks === match[0]) {
        continue;
      }

      // For implicit formatting, avoid trimming spaces before the caret
      if (!userInitiated && state.selection.ranges.some(({ from, to }) => from === to && line.to === to)) {
        isCompleted = false;
        continue;
      }

      apply({
        insert: lineBreaks,
        from: match.index + line.from,
        to: line.to,
      });
    }
  }

  return isCompleted;
}
