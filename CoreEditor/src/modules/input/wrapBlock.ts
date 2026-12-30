import { EditorSelection } from '@codemirror/state';
import { EditorView } from '@codemirror/view';

/**
 * Wrap selected blocks with a pair of mark.
 *
 * @param mark The mark, e.g., "*"
 */
export default function wrapBlock(mark: string, editor: EditorView) {
  const { state } = editor;
  if (state.selection.ranges.every(range => range.empty)) {
    return false;
  }

  editor.dispatch(state.changeByRange(({ from, to }) => {
    return {
      range: EditorSelection.range(from + mark.length, to + mark.length),
      changes: from === to
        ? { from, insert: mark }
        : [{ from, insert: mark }, { from: to, insert: mark }],
    };
  }));

  // Intercepted, default behavior is ignored
  return true;
}
