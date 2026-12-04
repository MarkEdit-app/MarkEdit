import { afterEach, beforeEach, describe, expect, jest, test } from '@jest/globals';
import { StateEffect } from '@codemirror/state';
import { previewMermaid } from '../src/styling/nodes/code';
import { previewMath } from '../src/styling/nodes/math';
import { previewTable } from '../src/styling/nodes/table';
import * as editor from './utils/editor';

const sources = [
  '```mermaid\ngraph TD; A --> B\n```',
  '| Name | Value |\n| --- | --- |\n| one | two |',
  '$$\nx = 1\n$$',
  '> $$\n> x = 1\n> $$',
  '> - $$\n>   x = 1\n>   $$',
];

describe('Preview migration', () => {
  beforeEach(() => {
    editor.setUp('');
    window.config.showPreviewButton = true;
    window.nativeModules.core = {
      ...window.nativeModules.core,
      notifyPreviewClicked: jest.fn(),
    };
  });

  afterEach(() => {
    window.editor.destroy();
    window.editor.dom.remove();
    jest.restoreAllMocks();
  });

  function load(source: string) {
    window.editor.dispatch({
      effects: StateEffect.appendConfig.of([previewMermaid, previewMath, previewTable]),
    });

    editor.setText(source);
    return window.editor.dom.querySelector<HTMLElement>('.cm-md-previewButton');
  }

  test.each(sources)('only shows the eye when configured: %s', source => {
    window.config.showPreviewButton = false;
    expect(load(source)).toBeNull();
    expect(editor.getText()).toBe(source);

    window.config.showPreviewButton = true;
    window.editor.dispatch({});
    expect(window.editor.dom.querySelectorAll('.cm-md-previewButton')).toHaveLength(1);
  });

  test.each(['````mermaid\n\n````', '$$\n\n## Heading', '$$$$', '> $$\n>\n> $$'])(
    'empty or unclosed blocks have no eye: %s', source => {
      expect(load(source)).toBeNull();
    },
  );

  test.each(sources)('clicking notifies native once without changing text or selection: %s', source => {
    const notify = jest.spyOn(window.nativeModules.core, 'notifyPreviewClicked');
    const button = load(source);
    if (button === null) throw new Error('Missing preview button');
    window.editor.dispatch({ selection: { anchor: 2, head: 5 } });

    const down = new MouseEvent('mousedown', { bubbles: true, cancelable: true });
    button.dispatchEvent(down);
    button.click();

    expect(down.defaultPrevented).toBe(true);
    expect(notify).toHaveBeenCalledTimes(1);
    expect(document.querySelector('dialog, iframe')).toBeNull();
    expect(editor.getText()).toBe(source);
    expect(window.editor.state.selection.main.anchor).toBe(2);
    expect(window.editor.state.selection.main.head).toBe(5);
  });

  test('clears hover before notifying native and keeps it cleared until reentry', () => {
    const button = load(sources[0]);
    const wrapper = button?.parentElement;
    if (!button || !wrapper) throw new Error('Missing preview widget');

    wrapper.dispatchEvent(new MouseEvent('mouseenter'));
    expect(wrapper.style.background).not.toBe('');

    const backgrounds: string[] = [];
    jest.spyOn(window.nativeModules.core, 'notifyPreviewClicked').mockImplementation(() => {
      backgrounds.push(wrapper.style.background);
      window.dispatchEvent(new Event('editor-colors-changed'));
      backgrounds.push(wrapper.style.background);
    });

    button.click();
    expect(backgrounds).toEqual(['', '']);
    expect(wrapper.style.background).toBe('');

    wrapper.dispatchEvent(new MouseEvent('mouseleave'));
    wrapper.dispatchEvent(new MouseEvent('mouseenter'));
    expect(wrapper.style.background).not.toBe('');
  });

  test('ordinary clicks do not prompt for installation', () => {
    const notify = jest.spyOn(window.nativeModules.core, 'notifyPreviewClicked');
    load(sources[0]);
    window.editor.contentDOM.click();
    expect(notify).not.toHaveBeenCalled();
  });
});
