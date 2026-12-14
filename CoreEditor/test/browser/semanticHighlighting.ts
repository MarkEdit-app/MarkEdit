import { EditorView } from '@codemirror/view';
import { forceParsing, highlightingFor } from '@codemirror/language';
import { markdown, markdownLanguage } from '@codemirror/lang-markdown';
import { html } from '@codemirror/lang-html';
import { bundledLanguages } from '../../src/languages';
import { classHighlighters, markdownExtensions } from '../../src/styling/markdown';
import { loadTheme } from '../../src/styling/themes';
import { tags } from '../../src/styling/builder';
import { setFontSize, setTheme } from '../../src/styling/config';
import { invisiblesExtension } from '../../src/styling/nodes/invisible';
import { InvisiblesBehavior } from '../../src/config';
import { styleSheets } from '../../src/common/store';
import fixture from '../fixtures/semantic-theme.css?raw';
import githubFixture from '../fixtures/github-light.css?raw';
import { runNordReference } from './nordTheme';
import { runNoctisReference } from './noctisTheme';
import { runCommonThemeControls } from './themeControls';
import { runPreviewColors } from './previewColors';
import { runBackgroundColor } from './backgroundColor';
import { runBlockBackgrounds } from './blockBackgrounds';
import { runScrollAnchoring } from './scrollAnchoring';

const source = [
  '**bold** *italic* ~~strike~~ `inline` [link](https://example.com)',
  '> quote',
  '```html\n<span title="text">content</span>\n<!-- comment -->\n```',
].join('\n\n');

const selectors = {
  bold: '.cm-markedit-markdown-bold:not(.cm-markedit-markdown-marker)',
  italic: '.cm-markedit-markdown-italic:not(.cm-markedit-markdown-marker)',
  strike: '.cm-markedit-markdown-strikethrough:not(.cm-markedit-markdown-marker)',
  quote: '.cm-markedit-markdown-quote:not(.cm-markedit-markdown-marker)',
  inlineCode: '.cm-markedit-markdown-inline-code',
  link: '.cm-markedit-markdown-link:not(.cm-markedit-markdown-marker)',
  boldMarker: '.cm-markedit-markdown-bold.cm-markedit-markdown-marker',
  codeMarker: '.cm-line:has(.cm-md-codeInfo) .cm-markedit-markdown-code-marker',
  tag: '.cm-markedit-syntax-tag',
  string: '.cm-markedit-syntax-string',
  comment: '.cm-markedit-syntax-comment',
  standardFunction: '.cm-markedit-syntax-function.cm-markedit-syntax-constant',
};

const properties = [
  'color',
  'text-shadow',
  'font-weight',
  'font-style',
  'text-decoration-line',
];

function equal(actual: string, expected: string, label: string) {
  if (actual !== expected) {
    throw new Error(`${label}: expected ${expected}, received ${actual}`);
  }
}

function runHeadingInvisibles() {
  const config = window.config;
  const editor = window.editor;
  const rootStyle = document.documentElement.style.cssText;
  window.config = { ...config, fontSize: 15, headerFontSizeDiffs: [5, 5], invisiblesBehavior: InvisiblesBehavior.always };
  setFontSize(15);

  const view = new EditorView({
    doc: '# One two\n\n## Three *four five*\n\nBody text',
    parent: document.body,
    extensions: [
      EditorView.editable.of(false),
      EditorView.editorAttributes.of({ style: 'position: absolute; top: 0; left: 0;' }),
      markdown({ base: markdownLanguage, extensions: markdownExtensions }),
      classHighlighters,
      loadTheme('github-light').extension,
      invisiblesExtension(InvisiblesBehavior.always, false),
    ],
  });

  try {
    if (!forceParsing(view, view.state.doc.length)) {
      throw new Error('Heading whitespace did not finish parsing');
    }

    const lines = view.contentDOM.querySelectorAll('.cm-line');
    const check = (sizes: number[]) => sizes.forEach((size, index) => {
      const line = lines.item(index * 2);
      const spaces = line.querySelectorAll('.cm-visibleSpace');
      if (spaces.length === 0) {
        throw new Error(`Missing visible spaces on line ${index * 2 + 1}`);
      }

      equal(getComputedStyle(line.querySelector('.cm-md-header') ?? line).fontSize, `${size}px`, `line ${index}/text size`);
      for (const space of spaces) {
        equal(getComputedStyle(space).fontSize, `${size}px`, `line ${index}/space size`);
        equal(getComputedStyle(space, '::before').fontSize, `${size}px`, `line ${index}/space glyph size`);
      }
    });

    check([20, 20, 15]);
    view.dom.style.setProperty('--markedit-editor-font-size', '17px');
    view.dom.style.setProperty('--markedit-markdown-heading1-font-size', '32px');
    view.dom.style.setProperty('--markedit-markdown-heading2-font-size', '24px');
    check([32, 24, 17]);
    view.dom.style.setProperty('--markedit-markdown-heading1-font-size', '12px');
    check([12, 24, 17]);

    for (const role of ['editor', 'markdown-heading1', 'markdown-heading2']) {
      view.dom.style.removeProperty(`--markedit-${role}-font-size`);
    }

    check([20, 20, 15]);
  } finally {
    view.destroy();
    view.dom.remove();
    window.config = config;
    window.editor = editor;

    styleSheets.fontSize?.remove();
    delete styleSheets.fontSize;
    document.documentElement.style.cssText = rootStyle;
  }
}

function withAncestorQueries(check: () => void) {
  const originals: { sheet: CSSStyleSheet; index: number; text: string }[] = [];
  try {
    for (const sheet of document.styleSheets) {
      for (let index = 0; index < sheet.cssRules.length; ++index) {
        const rule = sheet.cssRules[index];
        if (!(rule instanceof CSSSupportsRule) || !rule.conditionText.includes('color: revert-rule')) {
          continue;
        }

        // Force the older browser path without changing its generated declarations
        const text = rule.cssText;
        const condition = rule.conditionText.replace('revert-rule', 'markedit-unsupported');
        sheet.insertRule(text.replace(rule.conditionText, condition), index);
        sheet.deleteRule(index + 1);
        originals.push({ sheet, index, text });
      }
    }

    if (originals.length === 0) {
      throw new Error('Missing semantic feature queries');
    }

    check();
  } finally {
    for (const { sheet, index, text } of originals.reverse()) {
      sheet.insertRule(text, index);
      sheet.deleteRule(index + 1);
    }
  }
}

function run(theme: string) {
  const htmlLanguage = html().language;
  const view = new EditorView({
    doc: source,
    parent: document.body,
    extensions: [
      EditorView.editable.of(false),
      markdown({
        base: markdownLanguage,
        extensions: markdownExtensions,
        codeLanguages: info => info === 'html' ? htmlLanguage : null,
      }),
      classHighlighters,
      loadTheme(theme).extension,
    ],
  });

  const style = document.createElement('style');
  try {
    if (!forceParsing(view, view.state.doc.length)) {
      throw new Error(`${theme}: document did not finish parsing`);
    }

    // The HTML fixture has no standard-function tokens; use the real highlighter for this tag combination
    const classes = highlightingFor(view.state, [tags.standard(tags.function(tags.variableName))]);
    if (classes === null) {
      throw new Error('Standard function was not highlighted');
    }

    const standardFunction = view.contentDOM.appendChild(document.createElement('span'));
    standardFunction.className = classes;
    standardFunction.textContent = 'standardFunction';

    const elements = Object.fromEntries(Object.entries(selectors).map(([name, selector]) => {
      const element = view.dom.querySelector<HTMLElement>(selector);
      if (element === null) {
        throw new Error(`${theme}: missing ${name} token`);
      }

      return [name, element] as const;
    }));

    const sample = () => Object.fromEntries(Object.entries(elements).map(([name, element]) => {
      const computed = getComputedStyle(element);
      return [name, Object.fromEntries(properties.map(property => [property, computed.getPropertyValue(property)]))];
    }));

    const before = sample();
    if (theme === 'synthwave84' && before.quote['text-shadow'] === 'none') {
      throw new Error('SynthWave quote must exercise a nonempty shadow');
    }

    withAncestorQueries(() => {
      const legacy = sample();
      for (const name of Object.keys(selectors)) {
        for (const property of properties) {
          equal(legacy[name][property], before[name][property], `${theme}/${name}/legacy default ${property}`);
        }
      }
    });

    style.textContent = fixture;
    document.head.appendChild(style);

    const customized = sample();
    const colors: Record<keyof typeof selectors, string> = {
      bold: 'rgb(235, 203, 139)', italic: 'rgb(180, 142, 173)', strike: 'rgb(191, 97, 106)',
      quote: 'rgb(163, 190, 140)', inlineCode: 'rgb(143, 188, 187)', link: 'rgb(129, 161, 193)',
      boldMarker: 'rgb(124, 138, 159)', codeMarker: 'rgb(208, 135, 112)',
      tag: 'rgb(255, 203, 107)', string: 'rgb(195, 232, 141)', comment: 'rgb(135, 150, 176)',
      standardFunction: 'rgb(255, 203, 107)',
    };

    for (const [name, color] of Object.entries(colors)) {
      equal(customized[name].color, color, `${theme}/${name}/color`);
      for (const property of ['font-weight', 'font-style', 'text-decoration-line']) {
        equal(customized[name][property], before[name][property], `${theme}/${name}/${property}`);
      }
    }

    for (const name of ['quote', 'inlineCode', 'link']) {
      equal(customized[name]['text-shadow'], 'none', `${theme}/${name}/text-shadow`);
    }

    const rule = style.sheet?.cssRules[0];
    if (!(rule instanceof CSSStyleRule)) {
      throw new Error('Semantic theme fixture is missing its variable rule');
    }

    rule.style.setProperty('--markedit-syntax-constant-color', '#123456');
    rule.style.setProperty('--markedit-syntax-constant-text-shadow', '0 0 2px #123456');
    equal(getComputedStyle(standardFunction).color, colors.standardFunction, `${theme}/function over constant/color`);
    equal(getComputedStyle(standardFunction).textShadow, 'none', `${theme}/function over constant/shadow`);

    rule.style.removeProperty('--markedit-syntax-function-color');
    rule.style.removeProperty('--markedit-syntax-function-text-shadow');
    equal(getComputedStyle(standardFunction).color, 'rgb(18, 52, 86)', `${theme}/constant fallback/color`);
    equal(getComputedStyle(standardFunction).textShadow, 'rgb(18, 52, 86) 0px 0px 2px', `${theme}/constant fallback/shadow`);

    rule.style.removeProperty('--markedit-syntax-tag-color');
    equal(getComputedStyle(elements.tag).color, 'rgb(216, 222, 233)', `${theme}/general name fallback`);

    rule.style.removeProperty('--markedit-markdown-code-marker-color');
    equal(getComputedStyle(elements.codeMarker).color, 'rgb(124, 138, 159)', `${theme}/general marker fallback`);

    style.remove();
    const restored = sample();

    for (const name of Object.keys(selectors)) {
      for (const property of properties) {
        equal(restored[name][property], before[name][property], `${theme}/${name}/restored ${property}`);
      }
    }
  } finally {
    style.remove();
    view.destroy();
    view.dom.remove();
  }
}

async function runNestedMarkdown() {
  const languages = bundledLanguages(html());
  const nested = languages.find(language => language.name === 'Markdown');
  if (nested === undefined) {
    throw new Error('Bundled Markdown language is missing');
  }

  const updated = await nested.load();
  const original = markdown();
  const doc = '~~~~markdown\n`nestedInline`\n\n10. nestedItem\n\n> nestedQuote\n\n[nestedLink](https://example.com)\n\n```inner\nbody\n```\n~~~~';

  const createView = (language: typeof updated.language) => new EditorView({
    doc,
    parent: document.body,
    extensions: [
      EditorView.editable.of(false),
      EditorView.editorAttributes.of({ style: 'position: absolute; top: 0; left: 0;' }),
      markdown({
        base: markdownLanguage,
        extensions: markdownExtensions,
        codeLanguages: info => info === 'markdown' ? language : null,
      }),
      classHighlighters,
      loadTheme('synthwave84').extension,
    ],
  });

  const reference = createView(original.language);
  const view = createView(updated.language);
  const style = document.createElement('style');

  try {
    if (!forceParsing(reference, doc.length) || !forceParsing(view, doc.length)) {
      throw new Error('Nested Markdown did not finish parsing');
    }

    const cases = [
      { text: 'nestedInline', role: 'inline-code', color: 'rgb(143, 188, 187)' },
      { text: '10.', role: 'list-marker', color: 'rgb(124, 138, 159)' },
      { text: '> nestedQuote', role: 'quote-marker', color: 'rgb(124, 138, 159)' },
      { text: '[nestedLink]', role: 'link-marker', color: 'rgb(124, 138, 159)' },
      { text: '```inner', role: 'code-marker', color: 'rgb(208, 135, 112)' },
      { text: 'inner', role: 'code-info', color: 'rgb(136, 68, 34)' },
    ];

    const elementAt = (editor: EditorView, text: string) => {
      const { node } = editor.domAtPos(doc.indexOf(text), 1);
      const element = node instanceof Element ? node : node.parentElement;
      if (element === null) {
        throw new Error(`Missing nested Markdown token: ${text}`);
      }

      return element;
    };

    const comparedProperties = [...properties, 'font-family'];
    const baseline = cases.map(({ text, role }) => {
      const element = elementAt(view, text);
      if (!element.classList.contains(`cm-markedit-markdown-${role}`)) {
        throw new Error(`Missing nested Markdown role: ${role}`);
      }

      const before = getComputedStyle(elementAt(reference, text));
      const after = getComputedStyle(element);
      return Object.fromEntries(comparedProperties.map(property => {
        const value = before.getPropertyValue(property);
        equal(after.getPropertyValue(property), value, `nested/${role}/baseline ${property}`);
        return [property, value];
      }));
    });

    style.textContent = fixture;
    document.head.appendChild(style);
    const rule = style.sheet?.cssRules[0];
    if (!(rule instanceof CSSStyleRule)) {
      throw new Error('Nested Markdown fixture is missing its variable rule');
    }

    rule.style.setProperty('--markedit-markdown-code-info-color', '#884422');
    for (const { text, role, color } of cases) {
      equal(getComputedStyle(elementAt(view, text)).color, color, `nested/${role}/override`);
    }

    style.remove();
    cases.forEach(({ text, role }, index) => {
      const restored = getComputedStyle(elementAt(view, text));
      for (const property of comparedProperties) {
        equal(restored.getPropertyValue(property), baseline[index][property], `nested/${role}/restored ${property}`);
      }
    });
  } finally {
    style.remove();
    reference.destroy();
    reference.dom.remove();
    view.destroy();
    view.dom.remove();
  }
}

function runGitHubReference() {
  const doc = [
    '# Heading **bold heading** [heading link](https://heading.example) ~~heading strike~~ `heading code` &copy; \\*',
    '## *Italic heading*',
    'Setext\n======',
    '> # Quoted heading',
    '> **bold quote** and *italic quote* with [quoted link](https://quoted.example)',
    '**bold** *italic* ~~strike~~ `inline` [link](https://example.com)',
    '1. Item',
    '---',
    '```html\n<span title="value">content &amp;</span>\n<!-- comment -->\n```',
  ].join('\n\n');

  const rootStyle = document.documentElement.style.cssText;
  const style = document.createElement('style');
  setTheme(loadTheme('github-light'));

  const createView = (themeName: string) => {
    const theme = loadTheme(themeName);
    const host = document.body.appendChild(document.createElement('div'));
    host.style.setProperty('--markedit-markdown-heading-color', theme.colors.accent);
    host.style.setProperty('--markedit-markdown-heading-text-shadow', 'none');

    return new EditorView({
      doc,
      parent: host,
      extensions: [
        EditorView.editable.of(false),
        EditorView.editorAttributes.of({ style: 'position: absolute; top: 0; left: 0;' }),
        markdown({
          base: markdownLanguage,
          extensions: markdownExtensions,
          codeLanguages: info => info === 'html' ? html().language : null,
        }),
        classHighlighters,
        theme.extension,
      ],
    });
  };

  const reference = createView('github-light');
  const view = createView('solarized-light');

  try {
    const collect = (editor: EditorView) => {
      if (!forceParsing(editor, doc.length)) {
        throw new Error('GitHub reference did not finish parsing');
      }

      const elements = new Map<string, Element>([['editor', editor.dom]]);
      for (const text of [
        '# Heading', 'bold heading', 'heading link', 'Italic heading', 'Setext', '======', 'Quoted heading',
        'https://heading.example', 'heading strike', '`heading code`', 'heading code', '` &copy;', '&copy;', '\\*',
        'bold quote', 'italic quote', 'quoted link', 'https://quoted.example',
        '**bold**', 'bold**', 'italic*', 'strike', '`inline`', '[link]', 'https://example.com',
        '1.', '---', '```html', 'html', 'span', 'title', '"value"', '&amp;', '<!-- comment',
      ]) {
        const { node } = editor.domAtPos(doc.indexOf(text), 1);
        const element = node instanceof Element ? node : node.parentElement;
        if (element === null) {
          throw new Error(`GitHub reference is missing ${text}`);
        }

        elements.set(`markdown/${text}`, element);
      }

      // Probe tags not all emitted by HTML, using the same highlighters as parsed tokens
      const syntaxTags = {
        name: tags.name, literal: tags.literal, keyword: tags.keyword, self: tags.self,
        modifier: tags.modifier, operator: tags.operator, operatorKeyword: tags.operatorKeyword,
        punctuation: tags.punctuation, separator: tags.separator, processingInstruction: tags.processingInstruction,
        character: tags.character, string: tags.string, stringSpecial: tags.special(tags.string),
        escape: tags.escape, regexp: tags.regexp, url: tags.url,
        type: tags.typeName, typeDefinition: tags.definition(tags.typeName), class: tags.className,
        variable: tags.variableName, variableDefinition: tags.definition(tags.variableName),
        property: tags.propertyName, propertyDefinition: tags.definition(tags.propertyName),
        function: tags.function(tags.variableName), method: tags.function(tags.propertyName),
        functionDefinition: tags.function(tags.definition(tags.variableName)),
        methodDefinition: tags.function(tags.definition(tags.propertyName)),
        standardFunction: tags.standard(tags.function(tags.variableName)),
        standardType: tags.standard(tags.typeName),
        attribute: tags.attributeName, annotation: tags.annotation, namespace: tags.namespace,
        tag: tags.tagName, label: tags.labelName, constant: tags.constant(tags.name), color: tags.color,
        standard: tags.standard(tags.name), variableSpecial: tags.special(tags.variableName), macro: tags.macroName,
        atom: tags.atom, boolean: tags.bool, number: tags.number, meta: tags.meta, comment: tags.comment,
        inserted: tags.inserted, deleted: tags.deleted, changed: tags.changed, invalid: tags.invalid,
      };

      for (const [name, tag] of Object.entries(syntaxTags)) {
        const classes = highlightingFor(editor.state, [tag]);
        if (classes === null) {
          throw new Error(`GitHub reference is missing highlighting for ${name}`);
        }

        const element = editor.contentDOM.appendChild(document.createElement('span'));
        element.className = classes;
        element.textContent = name;
        elements.set(`syntax/${name}`, element);
      }

      // UI probes isolate theme paint from completion, search and selection timing
      editor.dom.classList.add('cm-focused');
      const ui = editor.dom.appendChild(document.createElement('div'));
      ui.innerHTML = `
        <span class="cm-cursor"></span><span class="cm-selectionBackground"></span>
        <span class="cm-matchingBracket"></span>
        <div class="cm-gutters"><div class="cm-lineNumbers"><span class="cm-activeLineGutter">1</span></div></div>
        <span class="cm-foldGutter cm-gutterHover"></span><span class="cm-foldPlaceholder">...</span>
        <span class="cm-searchMatch"></span><span class="cm-selectionMatch"></span>
        <div class="cm-tooltip-autocomplete"><ul><li>normal</li><li aria-selected="true"><span class="cm-completionMatchedText">match</span></li></ul></div>
        <span class="cm-visibleTab"></span><span class="cm-visibleSpace" content="."></span>
        <div class="cm-selectedVisible"><span class="cm-visibleTab"></span><span class="cm-visibleSpace" content="."></span></div>
        <span class="cm-md-activeIndicator"></span><span class="cm-md-inlineCode">inline</span>
      `;

      Array.from(ui.querySelectorAll('*')).forEach((element, index) => elements.set(`ui/${index}/${element.className}`, element));
      return elements;
    };

    const referenceElements = collect(reference);
    const elements = collect(view);
    const comparedProperties = [
      ...properties, 'background-color', 'background-image', 'border-top-color', 'border-left-color', 'box-shadow',
    ];

    const sample = (items: Map<string, Element>) => new Map(Array.from(items, ([name, element]) => [
      name,
      Object.fromEntries(comparedProperties.map(property => [
        property,
        getComputedStyle(element, element.classList.contains('cm-visibleSpace') ? '::before' : null).getPropertyValue(property),
      ])),
    ]));

    const expected = sample(referenceElements);
    const before = sample(elements);
    const compare = (actual: typeof expected, target: typeof expected, stage: string) => {
      const failures: string[] = [];
      for (const [name, values] of target) {
        for (const property of comparedProperties) {
          const value = actual.get(name)?.[property];
          if (value !== values[property]) {
            failures.push(`${name}/${property}: expected ${values[property]}, received ${value}`);
          }
        }
      }

      if (failures.length > 0) {
        throw new Error(`GitHub CSS reference ${stage}:\n${failures.join('\n')}`);
      }
    };

    const check = (tokenLocal: boolean) => {
      compare(sample(referenceElements), expected, 'GitHub defaults');
      compare(sample(elements), before, 'Solarized defaults');

      style.textContent = githubFixture;
      document.head.appendChild(style);
      compare(sample(elements), expected, 'over Solarized Light');

      style.remove();
      compare(sample(elements), before, 'restoration');

      const headingOverrides = [
        { text: '# Heading', role: 'marker' },
        { text: 'bold heading', role: 'bold' },
        { text: 'Italic heading', role: 'italic' },
        { text: 'heading link', role: 'link' },
      ];

      style.textContent = `.cm-editor {
        ${headingOverrides.map(({ role }) => `
          --markedit-markdown-${role}-color: #123456;
          --markedit-markdown-${role}-text-shadow: 0 0 2px #654321;
        `).join('\n')}
      }`;

      document.head.appendChild(style);
      const overridden = sample(elements);
      for (const { text, role } of headingOverrides) {
        const values = overridden.get(`markdown/${text}`);
        if (values === undefined) {
          throw new Error(`Missing heading override probe: ${role}`);
        }

        equal(values.color, 'rgb(18, 52, 86)', `heading/${role}/explicit color`);
        equal(values['text-shadow'], 'rgb(101, 67, 33) 0px 0px 2px', `heading/${role}/explicit shadow`);
      }

      style.textContent += `.cm-editor {
        --markedit-markdown-heading-uniform-color: #abcdef;
        --markedit-markdown-heading-uniform-text-shadow: none;
        --markedit-markdown-quote-uniform-color: #fedcba;
        --markedit-markdown-quote-uniform-text-shadow: none;
      }`;

      const uniform = sample(elements);
      const contexts = [
        { texts: headingOverrides.map(({ text }) => text), color: 'rgb(171, 205, 239)' },
        { texts: ['Quoted heading', 'bold quote', 'italic quote', 'quoted link'], color: 'rgb(254, 220, 186)' },
      ];

      for (const { texts, color } of contexts) {
        for (const text of texts) {
          const values = uniform.get(`markdown/${text}`);
          if (values === undefined) {
            throw new Error(`Missing uniform context probe: ${text}`);
          }

          equal(values.color, color, `${text}/uniform color`);
          equal(values['text-shadow'], 'none', `${text}/uniform shadow`);
        }
      }

      style.remove();
      compare(sample(elements), before, 'context override restoration');

      style.textContent = `
        .cm-markedit-markdown-bold {
          --markedit-markdown-bold-font-weight: normal;
          --markedit-markdown-bold-color: #123456;
          --markedit-markdown-bold-text-shadow: 0 0 2px #654321;
        }
        .cm-markedit-markdown-italic {
          --markedit-markdown-italic-font-style: normal;
        }
      `;

      document.head.appendChild(style);
      if (tokenLocal) {
        const bold = referenceElements.get('markdown/bold**');
        const italic = referenceElements.get('markdown/italic*');
        if (bold === undefined || italic === undefined) {
          throw new Error('Missing token-local formatting probes');
        }

        equal(getComputedStyle(bold).fontWeight, '400', 'token-local/font-weight');
        equal(getComputedStyle(bold).color, 'rgb(18, 52, 86)', 'token-local/color');
        equal(getComputedStyle(bold).textShadow, 'rgb(101, 67, 33) 0px 0px 2px', 'token-local/shadow');
        equal(getComputedStyle(italic).fontStyle, 'normal', 'token-local/font-style');
      } else {
        compare(sample(referenceElements), expected, 'legacy token-only values remain inactive');
      }

      style.remove();
      compare(sample(referenceElements), expected, 'token-local restoration');
    };

    check(CSS.supports('color', 'revert-rule'));
    withAncestorQueries(() => check(false));
  } finally {
    style.remove();
    for (const editor of [reference, view]) {
      const host = editor.dom.parentElement;
      editor.destroy();
      host?.remove();
    }

    styleSheets.accentColor?.remove();
    delete styleSheets.accentColor;
    document.documentElement.style.cssText = rootStyle;
  }
}

try {
  for (const theme of ['github-light', 'synthwave84']) {
    run(theme);
  }

  await runNestedMarkdown();
  await runPreviewColors();
  runBackgroundColor();
  runGitHubReference();
  runHeadingInvisibles();
  runNordReference(withAncestorQueries);
  runNoctisReference(withAncestorQueries);
  runCommonThemeControls(withAncestorQueries);
  runBlockBackgrounds(withAncestorQueries);
  await runScrollAnchoring();

  window.dispatchEvent(new CustomEvent('semantic-theme-result', {
    detail: {
      passed: true,
      message: `Semantic fixtures, theme controls, block backgrounds, preview colors, ancestor fallback, heading whitespace and scroll anchoring passed; token-local overrides ${CSS.supports('color', 'revert-rule') ? 'passed' : 'unavailable on this WebKit'}`,
    },
  }));
} catch (error) {
  window.dispatchEvent(new CustomEvent('semantic-theme-result', {
    detail: { passed: false, message: error instanceof Error ? `${error.message}\n${error.stack ?? ''}` : String(error) },
  }));
}
