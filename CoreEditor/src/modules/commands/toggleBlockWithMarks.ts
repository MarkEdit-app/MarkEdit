import { EditorSelection, SelectionRange } from '@codemirror/state';
import { syntaxTree } from '@codemirror/language';
import selectedRanges from '../selection/selectedRanges';
import selectWithRanges from '../selection/selectWithRanges';

/**
 * Toggle selection with mark pairs, such as **bold**, _italic_.
 *
 * @param leftMark Mark on the left side
 * @param rightMark Mark on the right side
 * @param mainNodeName The name of the main node around caret
 * @param markNodeName The name of the mark node around caret
 */
export default function toggleBlockWithMarks(leftMark: string, rightMark: string, mainNodeName?: string, markNodeName?: string) {
  const editor = window.editor;
  const state = editor.state;
  const hasNodeNames = mainNodeName !== undefined && markNodeName !== undefined;

  if (hasNodeNames) {
    // Ideally this should be a Set, but we are not going have tons of carets
    const nodeRanges: SelectionRange[] = [];
    const rangesToKeep: SelectionRange[] = [];

    // Go through all ranges, remove duplicate ones if we have multiple carets inside one node
    for (const range of selectedRanges()) {
      const tree = syntaxTree(state);
      const node = tree.resolve(range.from);

      if (node.name === mainNodeName && node.getChildren(markNodeName).length === 2) {
        if (nodeRanges.some(({ from, to }) => (node.from >= from && node.from <= to) || (node.to >= from && node.to <= to))) {
          continue;
        }

        nodeRanges.push(EditorSelection.range(node.from, node.to));
      }

      rangesToKeep.push(range);
    }

    selectWithRanges(rangesToKeep);
  }

  // Take care of all updates and merge them into a single one
  const updates = editor.state.changeByRange(range => {
    const { from, to } = range;
    if (hasNodeNames) {
      const tree = syntaxTree(state);
      const node = tree.resolve(from);

      // Remove marks if the caret is inside a formatted node
      if (node.name === mainNodeName) {
        const markNodes = node.getChildren(markNodeName);
        if (markNodes.length === 2) {
          const [markBegin, markEnd] = markNodes;
          const changes = state.changes([
            { from: node.from, to: markBegin.to },
            { from: markEnd.from, to: node.to },
          ]);

          return { range: range.map(changes), changes };
        } else {
          console.error(`Invalid length of marks: ${markNodes.length}`);
        }
      }
    }

    const start = from - leftMark.length;
    const end = to + rightMark.length;
    const isWrapped = start >= 0 && end <= state.doc.length
      && state.doc.sliceString(start, from) === leftMark
      && state.doc.sliceString(to, end) === rightMark;

    if (isWrapped) {
      return {
        range: EditorSelection.range(start, to - leftMark.length),
        changes: [{ from: start, to: from }, { from: to, to: end }],
      };
    }

    return {
      range: EditorSelection.range(from + leftMark.length, to + leftMark.length),
      changes: [{ from, insert: leftMark }, { from: to, insert: rightMark }],
    };
  });

  editor.dispatch(updates);
}
