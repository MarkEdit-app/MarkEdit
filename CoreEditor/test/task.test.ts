import { afterEach, beforeEach, describe, expect, jest, test } from '@jest/globals';
import { handleMouseDown, taskMarkerStyle } from '../src/styling/nodes/task';
import { Config } from '../src/config';
import * as editor from './utils/editor';

describe('Task marker decoration', () => {
  beforeEach(() => {
    // Plugin runs during EditorView construction and reads window.config,
    // so it must exist before setUp().
    window.config = {} as Config;
    // setUp() appends a new editor to document.body each time; clear stale ones.
    document.body.innerHTML = '';
  });

  afterEach(() => {
    jest.restoreAllMocks();
  });

  test('decorates mixed task lists with the correct state per line', () => {
    editor.setUp('- [ ] one\n- [x] two\n- [X] three', taskMarkerStyle);

    const markers = document.querySelectorAll('.cm-md-taskMarker');
    expect(markers.length).toBe(3);
    expect(markers[0].classList.contains('cm-md-taskMarker-unchecked')).toBe(true);
    expect(markers[0].classList.contains('cm-md-taskMarker-checked')).toBe(false);
    expect(markers[1].classList.contains('cm-md-taskMarker-checked')).toBe(true);
    expect(markers[1].classList.contains('cm-md-taskMarker-unchecked')).toBe(false);
    expect(markers[2].classList.contains('cm-md-taskMarker-checked')).toBe(true);
  });

  const clickTask = (index = 0) => {
    const marker = document.querySelectorAll<HTMLElement>('.cm-md-taskMarker')[index];
    expect(marker).toBeDefined();

    const event = new MouseEvent('mousedown', { cancelable: true, metaKey: true });
    Object.defineProperty(event, 'target', { value: marker });
    handleMouseDown(event);
  };

  test.each([
    ['> - [ ] مرحبا', '> - [x] مرحبا'],
    ['1. [ ] Hello - [x] sample', '1. [x] Hello - [x] sample'],
    ['1) [X] done', '1) [ ] done'],
    ['  -\t[ ]\ttodo', '  -\t[x]\ttodo'],
  ])('toggles only the parsed checkbox in %s', (source, expected) => {
    editor.setUp(source, taskMarkerStyle);
    clickTask();
    expect(editor.getText()).toBe(expected);
  });

  test('toggles a nested task without moving the selection', () => {
    editor.setUp('- [x] parent\n  - [ ] child', taskMarkerStyle);
    editor.selectRange(6, 12);
    clickTask(1);
    expect(editor.getText()).toBe('- [x] parent\n  - [x] child');
    expect(window.editor.state.selection.main).toMatchObject({ anchor: 6, head: 12 });
  });

  test('preserves the viewport when toggling a task', () => {
    editor.setUp('- [ ] todo', taskMarkerStyle);

    const scrollSnapshot = jest.spyOn(window.editor, 'scrollSnapshot');
    const dispatch = jest.spyOn(window.editor, 'dispatch');
    clickTask();

    expect(editor.getText()).toBe('- [x] todo');
    expect(scrollSnapshot).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith(expect.objectContaining({ effects: expect.anything() }));
  });
});
