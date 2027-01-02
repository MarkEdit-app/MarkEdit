import { EditorView } from '@codemirror/view';
import { resetEditor } from '../../src/core';
import { IndentBehavior, InvisiblesBehavior } from '../../src/config';

export async function runScrollAnchoring() {
  const config = window.config;
  const previousEditor = window.editor;
  const nativeModules = Object.getOwnPropertyDescriptor(window, 'nativeModules');
  const editorAPI = Object.getOwnPropertyDescriptor(MarkEdit, 'editorAPI');
  const host = document.body.appendChild(document.createElement('div'));
  host.id = 'editor';

  const style = document.head.appendChild(document.createElement('style'));
  style.textContent = `
    #editor { position: fixed; top: 40px; left: 40px; width: 640px; height: 340px; }
    #editor > .cm-editor { height: 100%; }
    #editor .cm-scroller { overflow: auto; }
  `;

  window.config = {
    ...config,
    theme: 'github-light',
    typewriterMode: false,
    focusMode: false,
    readOnlyMode: false,
    showLineNumbers: false,
    showActiveLineIndicator: false,
    lineWrapping: false,
    autoCharacterPairs: false,
    lineHeight: 1.5,
    fontSize: 14,
    fontFace: { family: 'monospace' },
    invisiblesBehavior: InvisiblesBehavior.never,
    indentBehavior: IndentBehavior.never,
  };

  Object.defineProperty(MarkEdit, 'editorAPI', { configurable: true, value: { setView() {} } });
  Object.defineProperty(window, 'nativeModules', {
    configurable: true,
    value: {
      core: {
        notifyBackgroundColorDidChange() {},
        notifyViewportScaleDidChange() {},
        notifyViewDidUpdate() {},
        notifyContentHeightDidChange() {},
        notifyContentOffsetDidChange() {},
        notifyCompositionEnded() {},
        notifyEditorDidBecomeIdle() {},
      },
      completion: { cancelCompletion() {} },
    },
  });

  const lines = Array.from({ length: 180 }, (_, index) =>
    `Paragraph ${index}: The reader should stay on this distinctive text.`,
  );

  const settle = () => new Promise<void>(resolve => {
    requestAnimationFrame(() => requestAnimationFrame(() => resolve()));
  });

  const close = (actual: number, expected: number, label: string) => {
    if (Math.abs(actual - expected) > 1.1) {
      throw new Error(`${label}: expected ${expected}, received ${actual}`);
    }
  };

  const position = (pos: number) => {
    const view = window.editor;
    const coords = view.coordsAtPos(pos);
    if (coords === null) {
      throw new Error(`Reading position ${pos} is not rendered`);
    }

    return coords.top - view.scrollDOM.getBoundingClientRect().top;
  };

  const load = async (content = lines.join('\n'), extraOffset = 5) => {
    await resetEditor(content);
    await settle();

    const view = window.editor;
    view.scrollDOM.scrollTop = view.lineBlockAt(view.state.doc.line(75).from).top + extraOffset;
    await settle();

    const bounds = view.scrollDOM.getBoundingClientRect();
    const pos = view.posAtCoords({ x: Math.max(bounds.left, view.contentDOM.getBoundingClientRect().left) + 1, y: bounds.top + 1 });
    if (pos === null) {
      throw new Error('Cannot locate visible reading position');
    }

    const line = view.state.doc.lineAt(pos);
    return { text: line.text, column: pos - line.from, offset: position(pos), top: view.scrollDOM.scrollTop };
  };

  const checkAnchor = async (content: string, anchor: Awaited<ReturnType<typeof load>>, label: string) => {
    await resetEditor(content, undefined, false);
    await settle();
    const start = window.editor.state.doc.toString().indexOf(anchor.text);
    if (start === -1) {
      throw new Error(`${label}: fixture lost its reading anchor`);
    }

    close(position(start + anchor.column), anchor.offset, label);
  };

  try {
    for (const [label, content] of [
      ['insertions above and edits below', ['New material\n'.repeat(30), ...lines.slice(0, -2), 'Changed ending'].join('\n')],
      ['deletions above', lines.slice(30).join('\n')],
      ['moved reading section', [...lines.slice(0, 70), ...lines.slice(80, 120), ...lines.slice(70, 80), ...lines.slice(120)].join('\n')],
    ]) {
      await checkAnchor(content, await load(), label);
    }

    for (const content of [['New introduction', ...lines], [...lines, ...lines]]) {
      await load();
      const revealReset = resetEditor(content.join('\n'), undefined, false);

      // Allow navigation during the temporary scrollbar-hiding workaround
      window.editor.scrollDOM.style.overflow = 'auto';
      const revealPosition = window.editor.state.doc.line(120).from;
      window.editor.dispatch({ effects: EditorView.scrollIntoView(revealPosition, { y: 'start', yMargin: 0 }) });

      await revealReset;
      await settle();
      close(position(revealPosition), 0, 'scroll effects without selection changes supersede restoration');
    }

    await load();
    const scrollingReset = resetEditor([...lines, ...lines].join('\n'), undefined, false);
    window.editor.scrollDOM.scrollTop = 500;

    await scrollingReset;
    await settle();
    close(window.editor.scrollDOM.scrollTop, 500, 'scrolling supersedes pending restoration');

    const rapidAnchor = await load();
    await Promise.all([
      resetEditor(['First insertion', ...lines].join('\n'), undefined, false),
      checkAnchor(['Second insertion', 'First insertion', ...lines].join('\n'), rapidAnchor, 'consecutive anchored reloads'),
    ]);

    window.config.lineWrapping = true;
    const wrapped = [...lines];
    wrapped[74] = 'A long reading paragraph with wrapped visual lines. '.repeat(100);

    const wrappedAnchor = await load(wrapped.join('\n'), 220);
    if (wrappedAnchor.column === 0 || wrappedAnchor.offset > 0) {
      throw new Error('Wrapped-line fixture did not scroll into a partially visible visual line');
    }

    await checkAnchor(['New material\n'.repeat(25), ...wrapped].join('\n'), wrappedAnchor, 'partially visible wrapped paragraph');
    window.config.lineWrapping = false;
    const wide = lines.map(line => `${line} ${'Long horizontal content. '.repeat(15)}`);
    const wideAnchor = await load(wide.join('\n'));
    window.editor.scrollDOM.scrollLeft = 180;

    await settle();
    const left = window.editor.scrollDOM.scrollLeft;
    await checkAnchor(['New line above', ...wide].join('\n'), wideAnchor, 'horizontal scroll and reading anchor');
    close(window.editor.scrollDOM.scrollLeft, left, 'horizontal offset');

    for (const [label, content] of [
      ['unchanged content', lines.join('\n')],
      ['ambiguous duplicated content', [...lines, ...lines].join('\n')],
      ['entirely replaced content', lines.map((_, index) => `Unrelated replacement ${index}`).join('\n')],
      ['shorter replacement', 'Short replacement'],
      ['empty replacement', ''],
    ]) {
      const { top } = await load();
      await Promise.all([
        resetEditor(lines.join('\n'), undefined, false),
        resetEditor(content, undefined, false),
      ]);

      await settle();
      const scroller = window.editor.scrollDOM;
      close(scroller.scrollTop, Math.min(top, scroller.scrollHeight - scroller.clientHeight), label);
    }

    await load();
    await resetEditor(['New introduction', ...lines].join('\n'), { anchor: 0, head: 0 }, false);
    await settle();
    close(window.editor.scrollDOM.scrollTop, 0, 'explicit selection overrides anchoring');

    await resetEditor(['Another introduction', ...lines].join('\n'), undefined, false);
    await settle();
    close(window.editor.scrollDOM.scrollTop, 0, 'top of document stays at top');

    window.config.typewriterMode = true;
    host.style.height = '100vh';
    host.style.top = '0';

    for (const content of ['# Heading\n' + lines.join('\n'), 'One line', '']) {
      await resetEditor(content);
      await settle();
      const view = window.editor;
      const caret = view.coordsAtPos(0);
      if (caret === null) {
        throw new Error('First typewriter caret is not rendered');
      }

      const midpoint = view.scrollDOM.getBoundingClientRect().top + view.scrollDOM.clientHeight / 2;
      close((caret.top + caret.bottom) / 2, midpoint, 'first caret at the top scroll limit');
      if (view.scrollDOM.scrollTop !== 0) {
        throw new Error(`Typewriter mode opened with a scroll offset of ${view.scrollDOM.scrollTop}`);
      }
    }
  } finally {
    window.editor.destroy();
    window.editor = previousEditor;
    window.config = config;
    host.remove();
    style.remove();

    if (nativeModules === undefined) {
      Reflect.deleteProperty(window, 'nativeModules');
    } else {
      Object.defineProperty(window, 'nativeModules', nativeModules);
    }

    if (editorAPI === undefined) {
      Reflect.deleteProperty(MarkEdit, 'editorAPI');
    } else {
      Object.defineProperty(MarkEdit, 'editorAPI', editorAPI);
    }
  }
}
