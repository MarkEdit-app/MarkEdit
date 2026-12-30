import { EditorSelection, Line } from '@codemirror/state';
import { Command, Direction, EditorView, KeyBinding } from '@codemirror/view';

export const wordSelection = EditorView.mouseSelectionStyle.of((editor, event) => {
  if (event.button !== 0 || event.detail !== 2) {
    return null;
  }

  const { line, column } = positionAt(editor, event);
  if (line.length === 0 || line.text.charCodeAt(column) < 128) {
    return null;
  }

  let start = segmentAt(line, column);
  let selection = editor.state.selection;
  return {
    get(current, extend, multiple) {
      let range = start;
      if (current !== event) {
        const target = positionAt(editor, current);
        range = segmentAt(target.line, target.column);
      }

      if (extend) {
        return selection.replaceRange(selection.main.extend(range.from, range.to));
      }

      if (range.from < start.from) {
        range = EditorSelection.range(start.to, range.from);
      } else if (range.to > start.to) {
        range = EditorSelection.range(start.from, range.to);
      }

      return multiple ? selection.addRange(range) : EditorSelection.create([range]);
    },
    update(update) {
      if (update.docChanged) {
        start = start.map(update.changes);
        selection = selection.map(update.changes);
      }
    },
  };
});

export const tokenizerKeymap: KeyBinding[] = [
  { mac: 'Alt-ArrowLeft', run: wordCommand('backward', 'move'), shift: wordCommand('backward', 'select') },
  { mac: 'Alt-ArrowRight', run: wordCommand('forward', 'move'), shift: wordCommand('forward', 'select') },
  { mac: 'Alt-Backspace', run: wordCommand('backward', 'delete') },
  { mac: 'Alt-Delete', run: wordCommand('forward', 'delete') },
];

export const wordSegmenter = new Intl.Segmenter(
  undefined,
  { granularity: 'word' },
);

function segmentAt(line: Line, column: number) {
  // Keep punctuation and emoji as selectable units, even when they aren't word-like
  const segment = wordSegmenter.segment(line.text).containing(column);
  if (segment === undefined) {
    return EditorSelection.cursor(line.from);
  }

  const from = line.from + segment.index;
  return EditorSelection.undirectionalRange(from, from + segment.segment.length);
}

function positionAt(editor: EditorView, event: MouseEvent) {
  const { pos, assoc } = editor.posAndSideAtCoords({ x: event.clientX, y: event.clientY }, false);
  const line = editor.state.doc.lineAt(pos);
  const column = Math.max(0, Math.min(line.length - 1, pos - line.from - (assoc < 0 ? 1 : 0)));
  return { line, column };
}

function wordIndex(text: string, column: number, forward: boolean) {
  const step = forward ? 1 : -1;
  let index = forward ? column : column - 1;
  while (/\s/.test(text.charAt(index))) {
    index += step;
  }

  // CodeMirror groups ASCII and adjacent CJK words together. Segment mixed runs too
  let edge = index;
  while (/\w/.test(text.charAt(edge))) {
    edge += step;
  }

  return text.charCodeAt(edge) >= 128 ? index : undefined;
}

function wordCommand(direction: 'backward' | 'forward', action: 'move' | 'select' | 'delete'): Command {
  return editor => {
    const { state } = editor;
    const { main, ranges } = state.selection;
    if (ranges.length > 1 || (action === 'delete' && (state.readOnly || !main.empty))) {
      return false;
    }

    const forward = direction === 'forward';
    const reverse = action === 'select' && main.undirectional && !forward;
    const head = reverse ? main.anchor : main.head;
    const line = state.doc.lineAt(head);
    const column = head - line.from;
    const index = wordIndex(line.text, column, forward);
    if (index === undefined) {
      return false;
    }

    const word = segmentAt(line, index);
    const pos = forward ? word.to : word.from;
    if (action === 'delete') {
      const from = Math.min(head, pos);
      editor.dispatch({
        changes: { from, to: Math.max(head, pos) },
        selection: EditorSelection.cursor(from),
        scrollIntoView: true,
        userEvent: `delete.${direction}`,
      });
    } else {
      // Leave visual movement across RTL runs and at either boundary to CodeMirror
      const destination = pos - line.from;
      if (editor.textDirectionAt(head) === Direction.RTL || editor.bidiSpans(line).some(span =>
        span.dir === Direction.RTL && span.from <= Math.max(column, destination) && Math.min(column, destination) <= span.to,
      )) {
        return false;
      }

      const anchor = reverse ? main.head : main.anchor;
      editor.dispatch({
        selection: action === 'select' ? EditorSelection.range(anchor, pos) : EditorSelection.cursor(pos),
        scrollIntoView: true,
        userEvent: 'select',
      });
    }

    return true;
  };
}
