import { Compartment, EditorSelection, EditorState } from '@codemirror/state';
import { Decoration, drawSelection, EditorView, lineNumbers, WidgetType } from '@codemirror/view';
import { codeFolding, foldEffect, foldedRanges, forceParsing, unfoldEffect } from '@codemirror/language';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { yamlFrontmatter } from '@codemirror/lang-yaml';
import { classHighlighters, markdownExtensions, renderExtensions } from '../../src/styling/markdown';
import { loadTheme } from '../../src/styling/themes';
import { lineIndicatorLayer } from '../../src/styling/nodes/line';

class PositionedWidget extends WidgetType {
  toDOM() {
    const dom = document.createElement('span');
    dom.className = 'block-background-widget';
    dom.style.cssText = 'position:absolute;top:4px;right:4px;width:8px;height:8px;';
    return dom;
  }
}

export function runBlockBackgrounds(withAncestorQueries: (check: () => void) => void) {
  const previousEditor = window.editor;
  const wrapping = new Compartment;
  const direction = new Compartment;
  const doc = [
    '---\ntitle: note\n---',
    `\`\`\`text\nfirst code line ${'long content '.repeat(30)}\nsecond code line\n\`\`\``,
    '> ```text\n> quoted code\n> ```',
    '| A | B |\n| --- | --- |\n| one | two |',
    ...Array.from({ length: 80 }, (_, index) => `paragraph ${index}\n\n\`\`\`\nlast block ${index}\n\`\`\``),
  ].join('\n\n');

  const start = doc.indexOf('first code line');
  const view = new EditorView({
    doc,
    parent: document.body,
    extensions: [
      EditorView.editorAttributes.of({ style: 'position:absolute;top:0;left:0;width:500px;height:400px;' }),
      EditorView.theme({
        '.cm-scroller': { overflow: 'auto' },
        '.cm-scroller::-webkit-scrollbar': { width: '17px', height: '17px' },
        '.cm-md-codeBlockWrapper': { borderRadius: '12px', position: 'relative', zIndex: '0' },
      }),
      EditorView.editable.of(false),
      EditorState.allowMultipleSelections.of(true),
      drawSelection(),
      codeFolding(),
      wrapping.of([]),
      direction.of([]),
      yamlFrontmatter({ content: markdown({ base: markdownLanguage, extensions: markdownExtensions }) }),
      classHighlighters,
      renderExtensions,
      loadTheme('github-light').extension,
      EditorView.decorations.of(Decoration.set([
        Decoration.widget({ widget: new PositionedWidget(), side: 1 }).range(start),
      ])),
    ],
  });

  window.editor = view;
  const colors = document.createElement('style');
  colors.textContent = `
    .cm-editor {
      --markedit-markdown-code-block-background-color: rgb(250, 200, 100);
      --markedit-markdown-frontmatter-background-color: rgb(100, 200, 250);
      --markedit-markdown-table-background-color: rgb(200, 100, 250);
    }
  `;

  const measure = () => {
    view.requestMeasure();
    view.coordsAtPos(view.viewport.from);
  };

  const requireElement = (selector: string) => {
    const element = view.dom.querySelector<HTMLElement>(selector);
    if (element === null) {
      throw new Error(`Missing block-background element: ${selector}`);
    }

    return element;
  };

  const equal = (actual: unknown, expected: unknown, label: string) => {
    if (actual !== expected) {
      throw new Error(`${label}: expected ${String(expected)}, received ${String(actual)}`);
    }
  };

  const geometry = () => {
    const layer = requireElement('.cm-md-blockBackgroundLayer');
    const selection = requireElement('.cm-selectionLayer');
    if (Number(layer.style.zIndex) >= Number(selection.style.zIndex)) {
      throw new Error('Block backgrounds must remain below selection');
    }

    equal(getComputedStyle(layer).pointerEvents, 'none', 'Background hit testing');
    const pairs = [
      ['codeBlock', 'rgb(250, 200, 100)'],
      ['frontMatter', 'rgb(100, 200, 250)'],
      ['table', 'rgb(200, 100, 250)'],
    ];

    for (const [name, color] of pairs) {
      const wrappers = [...view.contentDOM.querySelectorAll<HTMLElement>(`.cm-md-${name}Wrapper`)];
      const backgrounds = [...layer.querySelectorAll<HTMLElement>(`.cm-md-${name}Background`)];
      equal(backgrounds.length, wrappers.length, `${name} background count`);

      wrappers.forEach((wrapper, index) => {
        equal(getComputedStyle(backgrounds[index]).backgroundColor, color, `${name} paint`);
        const rect = wrapper.getBoundingClientRect();
        const backgroundRect = backgrounds[index].getBoundingClientRect();
        for (const key of ['left', 'top', 'width', 'height'] as const) {
          if (Math.abs(rect[key] - backgroundRect[key]) > 0.5) {
            throw new Error(`${name} ${key}: ${rect[key]} != ${backgroundRect[key]}`);
          }
        }
      });
    }
  };

  try {
    if (!forceParsing(view, doc.length, 1000)) {
      throw new Error('Block-background document did not finish parsing');
    }

    view.dispatch({ selection: EditorSelection.create([
      EditorSelection.range(start, start + 30),
      EditorSelection.range(doc.indexOf('| one'), doc.indexOf('| one') + 10),
    ]) });

    equal(view.state.selection.ranges.length, 2, 'Multiple selection ranges');
    measure();

    const wrapper = requireElement('.cm-md-codeBlockWrapper');
    const widget = requireElement('.block-background-widget');
    const parent = widget.offsetParent;
    const before = wrapper.getBoundingClientRect().toJSON();

    const check = () => {
      document.head.appendChild(colors);
      measure();
      geometry();
      equal(getComputedStyle(wrapper).backgroundColor, 'rgba(0, 0, 0, 0)', 'Wrapper stays transparent');
      equal(widget.offsetParent, parent, 'Absolute widget positioning');
      equal(JSON.stringify(wrapper.getBoundingClientRect().toJSON()), JSON.stringify(before), 'Wrapper geometry');

      colors.remove();
      equal(getComputedStyle(requireElement('.cm-md-codeBlockBackground')).backgroundColor, 'rgba(0, 0, 0, 0)', 'Background removal');
    };

    check();
    withAncestorQueries(check);
    document.head.appendChild(colors);

    equal(getComputedStyle(requireElement('.cm-md-codeBlockBackground')).borderRadius, '12px', 'Rounded block background');
    geometry();

    view.dom.style.setProperty('--markedit-markdown-code-block-background-color', 'rgba(10, 20, 30, 0.5)');
    equal(getComputedStyle(requireElement('.cm-md-codeBlockBackground')).backgroundColor, 'rgba(10, 20, 30, 0.5)', 'Live translucent color');
    view.dom.style.removeProperty('--markedit-markdown-code-block-background-color');
    wrapper.style.backgroundColor = 'rgb(12, 34, 56)';
    equal(getComputedStyle(wrapper).backgroundColor, 'rgb(12, 34, 56)', 'Raw wrapper background is unchanged');
    wrapper.style.backgroundColor = '';

    view.dom.style.transformOrigin = 'top left';
    view.dom.style.transform = 'scale(1.25, 1.5)';
    measure();
    geometry();

    view.dom.style.transform = '';
    view.scrollDOM.scrollLeft = 60;
    measure();

    if (view.scrollDOM.scrollLeft <= 0) {
      throw new Error('Horizontal scrolling was not exercised');
    }

    geometry();
    const setDirection = (dir: 'ltr' | 'rtl', contentDirection?: 'ltr' | 'rtl') => {
      view.dispatch({
        effects: direction.reconfigure([
          EditorView.theme({ '&': { direction: dir } }),
          contentDirection ? EditorView.contentAttributes.of({ dir: contentDirection }) : [],
          lineNumbers(),
          lineIndicatorLayer,
        ]),
      });
      measure();
    };

    setDirection('rtl');
    view.scrollDOM.scrollLeft = -40;
    measure();

    if (view.scrollDOM.scrollLeft >= 0) {
      throw new Error('RTL horizontal scrolling was not exercised');
    }

    if (view.scrollDOM.clientWidth === view.scrollDOM.offsetWidth) {
      throw new Error('RTL scrollbar did not occupy any width');
    }

    const content = view.contentDOM.getBoundingClientRect();
    const indicator = requireElement('.cm-md-activeIndicator').getBoundingClientRect();
    equal(indicator.left, content.left, 'Scrolled RTL active line starts at the content edge');
    equal(indicator.right, content.right, 'Scrolled RTL active line ends before the gutter');

    geometry();
    for (const dir of ['ltr', 'rtl'] as const) {
      const contentDirection = dir === 'ltr' ? 'rtl' : 'ltr';
      setDirection(dir, contentDirection);
      equal(getComputedStyle(view.contentDOM).direction, contentDirection, 'Content direction override');
      equal(getComputedStyle(view.scrollDOM).direction, dir, 'Scroller direction');
      const activeLine = requireElement('.cm-md-activeIndicator').getBoundingClientRect();
      equal(activeLine.left, view.contentDOM.getBoundingClientRect().left, `Active line in ${dir} scroller`);
      geometry();
    }

    view.dom.style.transform = 'scale(1.25, 1.5)';
    for (const dir of ['ltr', 'rtl'] as const) {
      setDirection(dir);
      view.scrollDOM.scrollLeft = dir === 'ltr' ? 80 : -80;
      view.scrollDOM.scrollTop = 30;
      view.dispatch({ selection: EditorSelection.cursor(start + 2) });
      measure();

      if (view.scrollDOM.scrollLeft === 0 || view.scrollDOM.scrollTop === 0) {
        throw new Error(`Scaled ${dir} scrolling was not exercised`);
      }

      const contentRect = view.contentDOM.getBoundingClientRect();
      const lineRect = requireElement('.cm-line:has(.block-background-widget)').getBoundingClientRect();
      const indicatorRect = requireElement('.cm-md-activeIndicator').getBoundingClientRect();

      for (const edge of ['left', 'right', 'top', 'bottom'] as const) {
        const expected = edge === 'left' || edge === 'right' ? contentRect[edge] : lineRect[edge];
        if (Math.abs(indicatorRect[edge] - expected) > 0.5) {
          throw new Error(`Scaled ${dir} active line ${edge}: ${indicatorRect[edge]} != ${expected}`);
        }
      }
    }

    view.dom.style.transform = '';
    view.scrollDOM.scrollTop = 0;
    view.dispatch({ effects: direction.reconfigure([]) });
    view.scrollDOM.scrollLeft = 0;
    view.dispatch({ effects: wrapping.reconfigure(EditorView.lineWrapping) });
    view.dom.style.width = '180px';

    measure();
    geometry();

    view.dispatch({ changes: { from: start, insert: 'extra text ' } });
    forceParsing(view, view.state.doc.length, 1000);
    measure();
    geometry();

    const fold = { from: view.state.doc.line(5).to, to: view.state.doc.line(8).from - 1 };
    view.dispatch({ effects: foldEffect.of(fold) });
    equal(foldedRanges(view.state).size, 1, 'Folded code block');
    measure();
    geometry();

    view.dispatch({ effects: unfoldEffect.of(fold) });
    measure();
    geometry();

    view.dispatch({ effects: EditorView.scrollIntoView(view.state.doc.length, { y: 'end' }) });
    measure();
    geometry();

    const backgroundCount = requireElement('.cm-md-blockBackgroundLayer').childElementCount;
    if (backgroundCount === 0 || backgroundCount >= 80) {
      throw new Error(`Backgrounds should follow the rendered viewport, received ${backgroundCount}`);
    }
  } finally {
    colors.remove();
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;
  }
}
