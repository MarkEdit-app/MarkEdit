import { EditorView } from '@codemirror/view';
import { bracketMatching, forceParsing, highlightingFor } from '@codemirror/language';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { html } from '@codemirror/lang-html';
import { classHighlighters, markdownExtensions } from '../../src/styling/markdown';
import { tags } from '../../src/styling/builder';
import { loadTheme } from '../../src/styling/themes';
import { setTheme } from '../../src/styling/config';
import { styleSheets } from '../../src/common/store';
import fixture from '../fixtures/nord.css?raw';

// Expected paint was measured with MarkEdit-theme-nord 1.1.0 (cm6-theme-nord 0.2.0,
// markedit-theming 0.17.0) over GitHub Dark, without user overrides.
export function runNordReference(withAncestorQueries: (check: () => void) => void) {
  const doc = '# Heading **headingBold**\n\n> quoted **quoteBold**\n\n**bold** *italic* `inline` [link](https://example.com)\n\n1. list\n\n---\n\n```html\n<span title="text">body</span>\n<!-- comment -->\n```';
  const rootStyle = document.documentElement.style.cssText;
  setTheme(loadTheme('github-dark'));

  const view = new EditorView({
    doc,
    parent: document.body,
    extensions: [
      EditorView.editable.of(false),
      EditorView.editorAttributes.of({ style: 'position: absolute; top: 0; left: 0;' }),
      markdown({
        base: markdownLanguage,
        extensions: markdownExtensions,
        codeLanguages: info => info === 'html' ? html().language : null,
      }),
      classHighlighters,
      bracketMatching(),
      loadTheme('github-dark').extension,
    ],
  });

  const style = document.createElement('style');
  const cases: { name: string; element: Element; expected: Record<string, string> }[] = [];
  const color = (hex: string) => `rgb(${[1, 3, 5].map(index => parseInt(hex.slice(index, index + 2), 16)).join(', ')})`;

  try {
    if (!forceParsing(view, doc.length)) {
      throw new Error('Nord reference did not finish parsing');
    }

    for (const [text, hex] of [
      ['#', '#8fbcbb'], ['Heading', '#5e81ac'], ['headingBold', '#5e81ac'],
      ['> ', '#8fbcbb'], ['quoted', '#b48ead'], ['**quoteBold', '#b48ead'], ['quoteBold', '#b48ead'],
      ['**bold**', '#8fbcbb'], ['bold**', '#5e81ac'],
      ['italic', '#5e81ac'], ['`inline`', '#8fbcbb'], ['inline', '#d8dee9'],
      ['[link]', '#8fbcbb'], ['link', '#a3be8c'], ['](https', '#8fbcbb'], ['https://', '#8fbcbb'],
      ['1.', '#8fbcbb'], ['---', '#ebcb8b'],
      ['```html', '#8fbcbb'], ['html', '#5e81ac'], ['span', '#b48ead'], ['title', '#ebcb8b'],
      ['"text"', '#a3be8c'], ['<!--', '#4c566a'],
    ]) {
      const { node } = view.domAtPos(doc.indexOf(text), 1);
      const element = node instanceof Element ? node : node.parentElement;
      if (element === null) {
        throw new Error(`Missing Nord Markdown token: ${text}`);
      }

      const expected: Record<string, string> = { color: color(hex) };
      if (['Heading', 'headingBold', 'bold**'].includes(text)) {
        expected['font-weight'] = '700';
      }

      if (text === 'inline') {
        expected['font-style'] = 'normal';
      }

      if (text === 'link' || text === 'https://') {
        expected['text-underline-position'] = 'under';
      }

      cases.push({ name: `markdown/${text}`, element, expected });
    }

    const syntax = [
      { tag: tags.name, hex: '#88c0d0' },
      { tag: tags.definition(tags.name), hex: '#a3be8c' },
      { tag: tags.definition(tags.variableName), hex: '#8fbcbb' },
      { tag: tags.definition(tags.propertyName), hex: '#88c0d0' },
      { tag: tags.definition(tags.typeName), hex: '#ebcb8b' },
      { tag: tags.function(tags.variableName), hex: '#8fbcbb' },
      { tag: tags.standard(tags.function(tags.variableName)), hex: '#8fbcbb' },
      { tag: tags.function(tags.propertyName), hex: '#88c0d0' },
      { tag: tags.typeName, hex: '#ebcb8b' }, { tag: tags.namespace, hex: '#b48ead' },
      { tag: tags.attributeName, hex: '#ebcb8b' }, { tag: tags.annotation, hex: '#b48ead' },
      { tag: tags.keyword, hex: '#5e81ac' }, { tag: tags.modifier, hex: '#b48ead' },
      { tag: tags.separator, hex: '#a3be8c' }, { tag: tags.brace, hex: '#8fbcbb' },
      { tag: tags.squareBracket, hex: '#bf616a' }, { tag: tags.angleBracket, hex: '#d08770' },
      { tag: tags.paren, hex: '#d8dee9' }, { tag: tags.invalid, hex: '#434c5e' },
      { tag: tags.meta, hex: '#88c0d0' },
    ];

    for (const { tag, hex } of syntax) {
      const classes = highlightingFor(view.state, [tag]);
      if (classes === null) {
        throw new Error(`Missing Nord syntax highlighting: ${tag}`);
      }

      const element = view.contentDOM.appendChild(document.createElement('span'));
      element.className = classes;
      element.textContent = String(tag);

      const expected: Record<string, string> = { color: color(hex) };
      if (tag === tags.invalid) {
        expected['border-bottom'] = '1px dotted rgb(211, 1, 2)';
      }

      if (tag === tags.meta) {
        expected['font-style'] = 'normal';
      }

      cases.push({ name: `syntax/${tag}`, element, expected });
    }

    // Use highlighted tokens to catch UI foregrounds losing to syntax colors.
    view.dom.classList.add('cm-focused');
    const line = view.contentDOM.appendChild(document.createElement('div'));
    line.className = 'cm-line';

    for (const [className, expected] of [
      ['cm-matchingBracket', { color: color('#434c5e'), outline: `1px solid ${color('#8fbcbb')}`, 'box-shadow': 'none' }],
      ['cm-nonmatchingBracket', {
        color: color('#a3be8c'), 'background-color': 'rgba(0, 0, 0, 0)', 'outline-style': 'none', 'box-shadow': 'none',
      }],
      ['cm-searchMatch', { outline: `1px solid ${color('#8fbcbb')}`, 'background-color': 'rgba(0, 0, 0, 0)' }],
      ['cm-searchMatch cm-searchMatch-selected', { color: 'rgb(0, 0, 0)', 'background-color': 'rgb(255, 255, 0)', 'outline-style': 'none' }],
      ['cm-selectionMatch', { color: color('#3b4252'), 'background-color': color('#e5e9f0') }],
    ] as const) {
      const element = line.appendChild(document.createElement('span'));
      element.className = `${className} ${highlightingFor(view.state, [tags.string])}`;
      element.textContent = 'match';
      cases.push({ name: className, element, expected });

      if (className === 'cm-matchingBracket' || className === 'cm-nonmatchingBracket' || className === 'cm-selectionMatch') {
        const nested = element.appendChild(document.createElement('span'));
        nested.className = element.className.split(' ').filter(name => name !== className).join(' ');
        nested.textContent = 'nested';
        cases.push({ name: `${className}/nested`, element: nested, expected: { color: expected.color } });
      }
    }

    const popup = view.dom.appendChild(document.createElement('div'));
    popup.className = 'cm-tooltip-autocomplete';
    popup.innerHTML = '<ul><li aria-selected="true">selected</li></ul>';

    const selected = popup.querySelector('li');
    if (selected === null) {
      throw new Error('Missing Nord completion probe');
    }

    cases.push(
      { name: 'completion', element: popup, expected: { 'background-color': 'rgba(46, 52, 64, 0.6)', 'background-image': 'none' } },
      { name: 'completion selected', element: selected, expected: { 'background-color': 'rgba(216, 222, 233, 0.1)', 'background-image': 'none' } },
    );

    const activeLine = view.dom.appendChild(document.createElement('div'));
    activeLine.className = 'cm-md-activeIndicator';
    cases.push({ name: 'active line', element: activeLine, expected: { 'background-color': 'rgba(76, 86, 106, 0.4)', 'box-shadow': 'none' } });

    const unmatched = line.querySelector('.cm-nonmatchingBracket');
    if (unmatched === null || getComputedStyle(unmatched).backgroundColor !== 'rgba(0, 0, 0, 0)' ||
        getComputedStyle(unmatched).boxShadow !== 'none') {
      throw new Error('GitHub Dark should not highlight an unmatched bracket');
    }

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
        throw new Error(`Nord ${restored ? 'restoration' : 'reference'}:\n${failures.join('\n')}`);
      }
    };

    const check = () => {
      compare(true);
      style.textContent = fixture;
      document.head.appendChild(style);

      compare(false);
      view.dom.classList.remove('cm-focused');

      const brackets = ':is(.cm-matchingBracket, .cm-nonmatchingBracket)';
      for (const bracket of line.querySelectorAll(`${brackets}, ${brackets} *`)) {
        const paint = getComputedStyle(bracket);
        if (paint.outlineStyle !== 'none' || paint.color !== color('#a3be8c')) {
          throw new Error(`Unfocused bracket should retain its syntax color without an outline: ${paint.color}, ${paint.outline}`);
        }
      }

      view.dom.classList.add('cm-focused');
      view.dom.style.setProperty('--markedit-line-active-box-shadow', 'inset 0 0 0 2px #123456');
      if (getComputedStyle(activeLine).boxShadow !== 'rgb(18, 52, 86) 0px 0px 0px 2px inset') {
        throw new Error('Active-line shadow override was not applied');
      }

      view.dom.style.removeProperty('--markedit-line-active-box-shadow');
      compare(false);
      style.remove();
      compare(true);
    };

    check();
    withAncestorQueries(check);
  } finally {
    style.remove();
    view.destroy();
    view.dom.remove();
    styleSheets.accentColor?.remove();
    delete styleSheets.accentColor;
    document.documentElement.style.cssText = rootStyle;
  }
}
