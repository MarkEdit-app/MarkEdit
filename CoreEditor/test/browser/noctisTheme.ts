import { EditorView } from '@codemirror/view';
import { forceParsing, highlightingFor } from '@codemirror/language';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { html } from '@codemirror/lang-html';
import { classHighlighters, markdownExtensions } from '../../src/styling/markdown';
import { tags } from '../../src/styling/builder';
import { loadTheme } from '../../src/styling/themes';
import { setTheme } from '../../src/styling/config';
import { styleSheets } from '../../src/common/store';
import fixture from '../fixtures/noctis-lilac.css?raw';

// Recorded from MarkEdit-theme-noctis-lilac 1.1.0 with @uiw/codemirror-theme-noctis-lilac
// 4.24.1 and markedit-theming 0.17.0, over GitHub Light without user overrides.
export function runNoctisReference(withAncestorQueries: (check: () => void) => void) {
  const doc = '# Heading\n\n> quoted\n\n**bold** *italic* [link](https://example.com)\n\n```html\n<span title="text">body</span>\n<!-- comment -->\n```';
  const rootStyle = document.documentElement.style.cssText;
  setTheme(loadTheme('github-light'));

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
      loadTheme('github-light').extension,
    ],
  });

  const style = document.createElement('style');
  const cases: { name: string; element: Element; expected: Record<string, string> }[] = [];

  try {
    if (!forceParsing(view, doc.length)) {
      throw new Error('Noctis reference did not finish parsing');
    }

    const pink = 'rgb(255, 87, 146)';
    const blue = 'rgb(88, 66, 255)';
    const syntax = [
      { tag: tags.keyword, color: pink, weight: '700' },
      { tag: tags.controlKeyword, color: pink, weight: '700' },
      { tag: tags.moduleKeyword, color: pink, weight: '700' },
      { tag: tags.definitionKeyword, color: pink, weight: '400' },
      { tag: tags.modifier, color: pink, weight: '400' },
      { tag: tags.self, color: 'rgb(230, 65, 0)', weight: '400' },
      { tag: tags.null, color: blue, weight: '400' },
      { tag: tags.atom, color: pink, weight: '700' },
      { tag: tags.unit, color: pink, weight: '700' },
      { tag: tags.operatorKeyword, color: pink, weight: '700' },
      { tag: tags.operator, color: pink, weight: '400' },
      { tag: tags.bool, color: blue, weight: '400' },
      { tag: tags.bracket, color: 'rgb(4, 49, 250)', weight: '400' },
      { tag: tags.paren, color: 'rgb(4, 49, 250)', weight: '400' },
      { tag: tags.brace, color: 'rgb(4, 49, 250)', weight: '400' },
      { tag: tags.squareBracket, color: 'rgb(4, 49, 250)', weight: '400' },
      { tag: tags.special(tags.brace), color: blue, weight: '400' },
      { tag: tags.angleBracket, color: 'rgb(153, 149, 183)', weight: '400' },
      { tag: tags.punctuation, color: 'rgb(12, 0, 107)', weight: '400' },
      { tag: tags.propertyName, color: 'rgb(250, 137, 0)', weight: '400' },
      { tag: tags.definition(tags.propertyName), color: 'rgb(0, 149, 168)', weight: '400' },
      { tag: tags.typeName, color: 'rgb(179, 105, 77)', weight: '400' },
      { tag: tags.definition(tags.typeName), color: 'rgb(0, 148, 240)', weight: '400' },
      { tag: tags.namespace, color: 'rgb(5, 80, 174)', weight: '400' },
      { tag: tags.annotation, color: 'rgb(5, 80, 174)', weight: '400' },
    ];

    for (const { tag, color, weight } of syntax) {
      const classes = highlightingFor(view.state, [tag]);
      if (classes === null) {
        throw new Error(`Missing Noctis syntax highlighting: ${tag}`);
      }

      const element = view.contentDOM.appendChild(document.createElement('span'));
      element.className = classes;
      element.textContent = String(tag);
      cases.push({ name: String(tag), element, expected: { color, 'font-weight': weight } });
    }

    for (const [text, color] of [
      ['Heading', 'rgb(12, 0, 107)'], ['quoted', 'rgb(12, 0, 107)'], ['bold', 'rgb(12, 0, 107)'],
      ['link', 'rgb(10, 48, 105)'], ['https://', 'rgb(31, 35, 40)'],
      ['span', 'rgb(0, 148, 240)'], ['title', 'rgb(230, 65, 0)'], ['"text"', 'rgb(0, 179, 104)'],
      ['<!--', 'rgb(153, 149, 183)'],
    ]) {
      const { node } = view.domAtPos(doc.indexOf(text), 1);
      const element = node instanceof Element ? node : node.parentElement;
      if (element === null) {
        throw new Error(`Missing Noctis Markdown token: ${text}`);
      }

      cases.push({ name: text, element, expected: { color } });
    }

    const sample = () => cases.map(({ element, expected }) => Object.fromEntries(
      Object.keys(expected).map(property => [property, getComputedStyle(element).getPropertyValue(property)]),
    ));

    const before = sample();
    const compare = (expected: Record<string, string>[], stage: string) => {
      const actual = sample();
      const failures: string[] = [];
      expected.forEach((properties, index) => {
        for (const [property, value] of Object.entries(properties)) {
          if (actual[index][property] !== value) {
            failures.push(`${cases[index].name}/${property}: expected ${value}, received ${actual[index][property]}`);
          }
        }
      });

      if (failures.length > 0) {
        throw new Error(`Noctis ${stage}:\n${failures.join('\n')}`);
      }
    };

    const check = () => {
      compare(before, 'defaults');
      style.textContent = fixture;
      document.head.appendChild(style);
      compare(cases.map(({ expected }) => expected), 'reference');
      style.remove();
      compare(before, 'restoration');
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
