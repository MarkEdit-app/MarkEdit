import { Decoration } from '@codemirror/view';
import { createDecos } from '../matchers/lezer';
import { createDecoPlugin } from '../helper';
import { setTaskMarkerStyle } from '../config';
import { applyChangesNoScroll } from '../../modules/selection';

const baseClass = 'cm-md-taskMarker';
const checkedClass = `${baseClass}-checked`;
const uncheckedClass = `${baseClass}-unchecked`;

export const taskMarkerStyle = createDecoPlugin(() => {
  return createDecos('TaskMarker', ({ from, to }) => {
    const doc = window.editor.state.doc;
    const line = doc.lineAt(from);

    // Keep the whole prefix clickable, but only edit the character inside the brackets
    const offset = from + 1 - line.from;
    const stateClass = doc.sliceString(from, to) === '[ ]' ? uncheckedClass : checkedClass;
    return Decoration.mark({
      attributes: {
        class: `${baseClass} ${stateClass}`,
        title: window.config.localizable?.cmdClickToToggleTodo ?? '',
        'data-task-offset': `${offset}`,
      },
    }).range(line.from, to);
  });
});

export function startClickable() {
  setTaskMarkerStyle(true);
}

export function stopClickable() {
  setTaskMarkerStyle(false);
}

export function handleMouseDown(event: MouseEvent) {
  const element = event.target as HTMLElement | null;
  const marker = element?.closest<HTMLElement>(`.${baseClass}`);
  if (marker?.dataset.taskOffset === undefined) {
    return;
  }

  const editor = window.editor;
  const line = editor.state.doc.lineAt(editor.posAtDOM(marker));
  const offset = Number(marker.dataset.taskOffset);
  const from = line.from + offset;

  applyChangesNoScroll(
    { from, to: from + 1, insert: line.text[offset] === ' ' ? 'x' : ' ' },
    { selection: editor.state.selection },
  );

  event.preventDefault();
  event.stopPropagation();
}
