import { EditorView } from '@codemirror/view';
import { forceParsing, highlightingFor } from '@codemirror/language';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { yamlFrontmatter } from '@codemirror/lang-yaml';
import { classHighlighters, markdownExtensions, renderExtensions } from '../../src/styling/markdown';
import { taskMarkerStyle } from '../../src/styling/nodes/task';
import { loadTheme } from '../../src/styling/themes';
import { tags } from '../../src/styling/builder';
import { setTheme } from '../../src/styling/config';
import { styleSheets } from '../../src/common/store';

export function runCommonThemeControls(withAncestorQueries: (check: () => void) => void) {
  const rootStyle = document.documentElement.style.cssText;
  const previousEditor = window.editor;
  setTheme(loadTheme('night-owl'));

  const doc = [
    '---\ntitle: note\n---',
    '# First **bold**', '## Second', '> # Quoted\n>\n> *emphasis* quote',
    '`inline`', '```text\ncode\n```', '| A | B |\n| - | - |\n| a | b |', '- [x] done', '- [ ] pending',
  ].join('\n\n');

  const view = new EditorView({
    doc,
    parent: document.body,
    extensions: [
      EditorView.editable.of(false),
      EditorView.editorAttributes.of({ style: 'position: absolute; top: 0; left: 0;' }),
      yamlFrontmatter({ content: markdown({ base: markdownLanguage, extensions: markdownExtensions }) }),
      classHighlighters,
      renderExtensions,
      taskMarkerStyle,
      EditorView.theme({
        '.cm-md-taskMarker': { textShadow: '1px 1px 2px #abcdef' },
        '.cm-md-taskMarker .cm-markedit-syntax-keyword': { textShadow: '2px 2px 3px #654321' },
      }),
      loadTheme('night-owl').extension,
    ],
  });

  const style = document.createElement('style');
  const cases: { name: string; element: Element; expected: Record<string, string> }[] = [];
  const elementAt = (text: string) => {
    const { node } = view.domAtPos(doc.indexOf(text), 1);
    const element = node instanceof Element ? node : node.parentElement;
    if (element === null) {
      throw new Error(`Missing theme-control token: ${text}`);
    }

    return element;
  };

  try {
    if (!forceParsing(view, doc.length)) {
      throw new Error('Theme-control document did not finish parsing');
    }

    for (const [tag, color] of [
      [tags.keyword, 'rgb(170, 17, 17)'],
      [tags.controlKeyword, 'rgb(17, 17, 17)'],
      [tags.moduleKeyword, 'rgb(34, 34, 34)'],
      [tags.operatorKeyword, 'rgb(51, 51, 51)'],
      [tags.operator, 'rgb(68, 68, 68)'],
      [tags.unit, 'rgb(85, 85, 85)'],
      [tags.variableName, 'rgb(102, 102, 102)'],
      [tags.local(tags.variableName), 'rgb(119, 119, 119)'],
      [tags.definition(tags.variableName), 'rgb(136, 136, 136)'],
    ] as const) {
      const classes = highlightingFor(view.state, [tag]);
      if (classes === null) {
        throw new Error(`Missing theme-control syntax classes: ${tag}`);
      }

      const element = view.contentDOM.appendChild(document.createElement('span'));
      element.className = classes;
      element.textContent = String(tag);
      cases.push({ name: String(tag), element, expected: { color } });
    }

    for (const [tag, expected] of [
      [tags.self, { 'font-style': 'normal', 'font-weight': '500' }],
      [tags.comment, { 'font-style': 'normal', 'font-weight': '500' }],
      [tags.inserted, { 'background-color': 'rgba(0, 128, 0, 0.15)' }],
      [tags.deleted, { 'background-color': 'rgba(192, 0, 0, 0.15)' }],
    ] as const) {
      const classes = highlightingFor(view.state, [tag]);
      if (classes === null) {
        throw new Error(`Missing theme-control formatting classes: ${tag}`);
      }

      const element = view.contentDOM.appendChild(document.createElement('span'));
      element.className = classes;
      element.textContent = String(tag);
      cases.push({ name: String(tag), element, expected });
    }

    cases.push(
      { name: 'heading1', element: elementAt('First'), expected: { color: 'rgb(18, 52, 86)', 'font-weight': '600' } },
      { name: 'heading2', element: elementAt('Second'), expected: { color: 'rgb(101, 67, 33)', 'font-weight': '500' } },
      { name: 'heading bold', element: elementAt('bold'), expected: { color: 'rgb(171, 205, 239)', 'font-weight': '700' } },
      { name: 'quoted heading', element: elementAt('Quoted'), expected: { color: 'rgb(119, 136, 153)', 'font-weight': '600' } },
      { name: 'quote text', element: elementAt('quote'), expected: { 'font-style': 'normal' } },
      { name: 'quote emphasis', element: elementAt('emphasis'), expected: { 'font-style': 'italic' } },
      { name: 'inline font', element: elementAt('inline'), expected: { 'font-family': 'Courier New, monospace' } },
      { name: 'code font', element: elementAt('code'), expected: { 'font-family': 'Courier New, monospace' } },
    );

    const surface = (name: string, selector: string, expected: Record<string, string>) => {
      const element = view.dom.querySelector(selector);
      if (element === null) {
        throw new Error(`Missing theme-control surface: ${name}`);
      }

      cases.push({ name, element, expected });
      return element;
    };

    surface('code block', '.cm-md-codeBlockWrapper', { 'background-color': 'rgba(128, 128, 128, 0.1)' });
    surface('frontmatter', '.cm-md-frontMatterWrapper', { 'background-color': 'rgba(96, 96, 96, 0.1)' });
    surface('table', '.cm-md-tableWrapper', { 'background-color': 'rgba(64, 64, 64, 0.1)' });

    cases.push({
      name: 'task marker',
      element: elementAt('[x]'),
      expected: { color: 'rgb(18, 52, 86)' },
    });

    const taskMarkers = ['checked', 'unchecked'].flatMap(state => {
      const marker = view.dom.querySelector(`.cm-md-taskMarker-${state}`);
      if (marker === null) {
        throw new Error(`Missing ${state} task marker`);
      }

      const nested = marker.appendChild(document.createElement('span'));
      nested.className = 'cm-markedit-syntax-keyword';
      nested.textContent = 'nested';
      return [marker, nested];
    });

    for (const [index, element] of taskMarkers.entries()) {
      cases.push({
        name: `task shadow ${index}`,
        element,
        expected: { 'text-shadow': 'rgb(18, 52, 86) 1px 2px 3px' },
      });
    }

    const ui = view.dom.appendChild(document.createElement('div'));
    ui.innerHTML = `
      <div class="cm-gutters"><div class="cm-lineNumbers"><span class="cm-activeLineGutter">1</span></div></div>
      <div class="cm-tooltip-autocomplete"><ul><li aria-selected="true">selected</li></ul></div>
    `;

    surface('active gutter', '.cm-activeLineGutter', { color: 'rgb(18, 52, 86)', 'background-color': 'rgb(204, 204, 204)' });
    surface('completion selection', '.cm-tooltip-autocomplete li', { color: 'rgb(101, 67, 33)' });

    const line = view.contentDOM.appendChild(document.createElement('div'));
    line.className = 'cm-line';
    line.innerHTML = '<span class="cm-searchMatch"><span>match</span></span><span class="cm-searchMatch cm-searchMatch-selected"><span>selected</span></span>';

    surface('search', '.cm-searchMatch:not(.cm-searchMatch-selected) span', { color: 'rgb(18, 52, 86)' });
    surface('selected search', '.cm-searchMatch-selected span', {
      color: 'rgb(101, 67, 33)', 'background-color': 'rgb(171, 205, 239)',
    });

    const selectedSearch = surface('selected search halo', '.cm-searchMatch-selected', {
      'box-shadow': 'rgb(171, 205, 239) 0px 0px 0px 2px, rgba(0, 0, 0, 0.4) 0px 0px 3px 2px',
    });

    const before = cases.map(({ element, expected }) => Object.fromEntries(
      Object.keys(expected).map(property => [property, getComputedStyle(element).getPropertyValue(property)]),
    ));

    const compare = (restored: boolean) => {
      const failures: string[] = [];
      cases.forEach(({ name, element, expected }, index) => {
        for (const [property, value] of Object.entries(restored ? before[index] : expected)) {
          const actual = getComputedStyle(element).getPropertyValue(property);
          if (actual !== value) {
            failures.push(`${name}/${property}: expected ${value}, received ${actual}`);
          }
        }
      });

      if (failures.length > 0) {
        throw new Error(`Common theme controls (${restored ? 'defaults' : 'overrides'}):\n${failures.join('\n')}`);
      }
    };

    style.textContent = `.cm-editor {
      --markedit-syntax-keyword-color: #aa1111;
      --markedit-syntax-keyword-control-color: #111111;
      --markedit-syntax-keyword-module-color: #222222;
      --markedit-syntax-keyword-operator-color: #333333;
      --markedit-syntax-operator-color: #444444;
      --markedit-syntax-unit-color: #555555;
      --markedit-syntax-variable-color: #666666;
      --markedit-syntax-variable-local-color: #777777;
      --markedit-syntax-variable-definition-color: #888888;
      --markedit-syntax-name-definition-color: #999999;
      --markedit-syntax-self-font-style: normal;
      --markedit-syntax-self-font-weight: 500;
      --markedit-syntax-comment-font-style: normal;
      --markedit-syntax-comment-font-weight: 500;
      /* Tint backgrounds lightly so the selection layer behind them remains visible. */
      --markedit-syntax-inserted-background-color: rgba(0, 128, 0, 0.15);
      --markedit-syntax-deleted-background-color: rgba(192, 0, 0, 0.15);
      --markedit-markdown-code-block-background-color: rgba(128, 128, 128, 0.1);
      --markedit-markdown-frontmatter-background-color: rgba(96, 96, 96, 0.1);
      --markedit-markdown-table-background-color: rgba(64, 64, 64, 0.1);
      --markedit-markdown-heading1-color: #123456;
      --markedit-markdown-heading1-font-weight: 600;
      --markedit-markdown-heading2-color: #654321;
      --markedit-markdown-heading2-font-weight: 500;
      --markedit-markdown-bold-color: #abcdef;
      --markedit-markdown-quote-color: #778899;
      --markedit-markdown-quote-font-style: normal;
      --markedit-monospace-font-family: "Courier New", monospace;
      --markedit-markdown-task-marker-color: #123456;
      --markedit-markdown-task-marker-text-shadow: 1px 2px 3px #123456;
      --markedit-gutter-active-color: #123456;
      --markedit-gutter-active-background-color: #cccccc;
      --markedit-completion-selected-color: #654321;
      --markedit-search-match-color: #123456;
      --markedit-search-match-selected-color: #654321;
      --markedit-search-match-selected-background-color: #abcdef;
    }`;

    const check = () => {
      compare(true);
      document.head.appendChild(style);

      compare(false);
      view.dom.style.setProperty('--markedit-markdown-task-marker-text-shadow', 'none');

      if (taskMarkers.some(element => getComputedStyle(element).textShadow !== 'none')) {
        throw new Error('Task marker shadow could not be disabled');
      }

      view.dom.style.removeProperty('--markedit-markdown-task-marker-text-shadow');
      compare(false);
      view.dom.style.setProperty('--markedit-search-match-selected-box-shadow', 'none');

      if (getComputedStyle(selectedSearch).boxShadow !== 'none') {
        throw new Error('Selected search shadow override was not applied');
      }

      view.dom.style.removeProperty('--markedit-search-match-selected-box-shadow');
      style.remove();
      compare(true);
    };

    check();
    withAncestorQueries(check);

    ui.innerHTML += `
      <span class="cm-foldGutter cm-gutterHover"></span><span class="cm-foldPlaceholder"></span>
      <div class="cm-selectedVisible">
        <span class="cm-visibleSpace"></span><span class="cm-visibleLineBreak"></span><span class="cm-visibleTab"></span>
      </div>
    `;

    const derivedCases = [
      ['.cm-tooltip-autocomplete', 'background-color', '#fff4dc', 85, 'completion-background', null],
      ['.cm-tooltip-autocomplete', 'border-top-color', '#38234f', 20, 'completion-border-color', null],
      ['.cm-foldGutter', 'color', '#38234f', 40, 'fold-color', null],
      ['.cm-foldPlaceholder', 'color', '#38234f', 40, 'fold-color', null],
      ['.cm-visibleSpace', 'color', '#38234f', 60, 'invisibles-selected-color', '::before'],
      ['.cm-visibleLineBreak', 'color', '#38234f', 60, 'invisibles-selected-color', '::before'],
      ['.cm-visibleTab', 'background-color', '#38234f', 60, 'invisibles-selected-color', null],
    ] as const;

    const sample = () => derivedCases.map(([selector, property, , , , pseudo]) => {
      const element = ui.querySelector(selector);
      if (element === null) {
        throw new Error(`Missing derived-color surface: ${selector}`);
      }

      return getComputedStyle(element, pseudo).getPropertyValue(property);
    });

    const compareDerived = (expected: string[], phase: string) => {
      sample().forEach((actual, index) => {
        if (actual !== expected[index]) {
          throw new Error(`Derived ${derivedCases[index][0]} ${phase}: expected ${expected[index]}, received ${actual}`);
        }
      });
    };

    const original = sample();
    const probe = ui.appendChild(document.createElement('span'));
    const derived = derivedCases.map(([, , color, opacity]) => {
      probe.style.color = `color-mix(in srgb, ${color} ${opacity}%, transparent)`;
      return getComputedStyle(probe).color;
    });

    probe.remove();
    view.dom.style.setProperty('--markedit-editor-background-color', '#fff4dc');
    view.dom.style.setProperty('--markedit-editor-color', '#38234f');
    compareDerived(derived, 'editor-only overrides');

    for (const [, , , , role] of derivedCases) {
      view.dom.style.setProperty(`--markedit-${role}`, '#abcdef');
    }

    compareDerived(derivedCases.map(() => 'rgb(171, 205, 239)'), 'explicit component overrides');
    for (const [, , , , role] of derivedCases) {
      view.dom.style.removeProperty(`--markedit-${role}`);
    }

    compareDerived(derived, 'component overrides removed');
    view.dom.style.removeProperty('--markedit-editor-background-color');
    view.dom.style.removeProperty('--markedit-editor-color');
    compareDerived(original, 'editor overrides removed');
  } finally {
    style.remove();
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;
    styleSheets.accentColor?.remove();
    delete styleSheets.accentColor;
    document.documentElement.style.cssText = rootStyle;
  }
}
