import { EditorSelection, Text } from '@codemirror/state';

/**
 * Generally used to insert blocks like fenced code.
 */
export default function insertBlockWithMarks(marks: string) {
  const editor = window.editor;
  const { doc } = editor.state;

  const updates = editor.state.changeByRange(({ from, to }) => {
    const line = doc.lineAt(from);
    const opening = Text.of(line.from === from ? [marks, ''] : ['', marks, '']);
    const closing = Text.of(line.to === to ? ['', marks] : ['', marks, '']);
    const selected = doc.slice(from, to);
    const insert = opening.append(selected).append(closing);
    const anchor = from + opening.length;

    return {
      range: EditorSelection.range(anchor, anchor + selected.length),
      changes: { from, to, insert },
    };
  });

  editor.dispatch(updates);
}
