import { EditorView } from '@codemirror/view';
import { Language, languageDataProp, syntaxHighlighting } from '@codemirror/language';
import { markdownLanguage } from '@codemirror/lang-markdown';
import { Tag, tagHighlighter } from '@lezer/highlight';
import { tags } from './builder';
import { nestedMarkdownTags as nestedTags } from './markdownTags';
import { optionalVariableStyles } from './helper';

const colorProperties = ['color', 'text-shadow'] as const;
const fontProperties = ['font-weight', 'font-style'] as const;
const baseProperties = [...colorProperties, ...fontProperties] as const;

interface HighlightRole {
  name: `syntax-${string}` | `markdown-${string}`;
  tags: readonly Tag[];
  properties?: readonly (typeof baseProperties[number] | 'background-color' | 'text-underline-position' | 'border-bottom')[];
}

// General roles precede more specific roles, which win when both are customized
const syntaxRoles: readonly HighlightRole[] = [
  { name: 'syntax-name', tags: [tags.name] },
  { name: 'syntax-name-definition', tags: [tags.definition(tags.name)] },
  { name: 'syntax-literal', tags: [tags.literal] },
  { name: 'syntax-meta', tags: [tags.meta] },
  { name: 'syntax-processing-instruction', tags: [tags.processingInstruction] },
  { name: 'syntax-comment', tags: [tags.comment] },
  { name: 'syntax-keyword', tags: [tags.keyword, tags.modifier] },
  { name: 'syntax-keyword-definition', tags: [tags.definitionKeyword] },
  { name: 'syntax-keyword-modifier', tags: [tags.modifier] },
  { name: 'syntax-keyword-control', tags: [tags.controlKeyword] },
  { name: 'syntax-keyword-module', tags: [tags.moduleKeyword] },
  { name: 'syntax-self', tags: [tags.self] },
  { name: 'syntax-null', tags: [tags.null] },
  { name: 'syntax-unit', tags: [tags.unit] },
  { name: 'syntax-operator', tags: [tags.operator, tags.operatorKeyword] },
  { name: 'syntax-keyword-operator', tags: [tags.operatorKeyword] },
  { name: 'syntax-punctuation', tags: [tags.punctuation] },
  { name: 'syntax-separator', tags: [tags.separator] },
  { name: 'syntax-bracket', tags: [tags.bracket] },
  { name: 'syntax-bracket-curly', tags: [tags.brace] },
  { name: 'syntax-bracket-curly-special', tags: [tags.special(tags.brace)] },
  { name: 'syntax-bracket-square', tags: [tags.squareBracket] },
  { name: 'syntax-bracket-angle', tags: [tags.angleBracket] },
  { name: 'syntax-string', tags: [tags.string] },
  { name: 'syntax-string-special', tags: [tags.special(tags.string)] },
  { name: 'syntax-character', tags: [tags.character] },
  { name: 'syntax-regular-expression', tags: [tags.regexp] },
  { name: 'syntax-escape', tags: [tags.escape] },
  { name: 'syntax-url', tags: [tags.url] },
  { name: 'syntax-atom', tags: [tags.atom] },
  { name: 'syntax-boolean', tags: [tags.bool] },
  { name: 'syntax-number', tags: [tags.number] },
  { name: 'syntax-variable', tags: [tags.variableName] },
  { name: 'syntax-variable-local', tags: [tags.local(tags.variableName)] },
  { name: 'syntax-variable-definition', tags: [tags.definition(tags.variableName)] },
  { name: 'syntax-property', tags: [tags.propertyName] },
  { name: 'syntax-type', tags: [tags.typeName, tags.namespace] },
  { name: 'syntax-namespace', tags: [tags.namespace] },
  { name: 'syntax-class', tags: [tags.className] },
  { name: 'syntax-attribute', tags: [tags.attributeName, tags.annotation] },
  { name: 'syntax-annotation', tags: [tags.annotation] },
  { name: 'syntax-tag', tags: [tags.tagName] },
  { name: 'syntax-label', tags: [tags.labelName] },
  { name: 'syntax-constant', tags: [tags.color, tags.constant(tags.name), tags.standard(tags.name)] },
  { name: 'syntax-function', tags: [tags.function(tags.variableName), tags.function(tags.propertyName)] },
  { name: 'syntax-function-property', tags: [tags.function(tags.propertyName)] },
  { name: 'syntax-property-definition', tags: [tags.definition(tags.propertyName)] },
  { name: 'syntax-type-definition', tags: [tags.definition(tags.typeName)] },
  { name: 'syntax-macro', tags: [tags.macroName, tags.special(tags.variableName)] },
  { name: 'syntax-variable-special', tags: [tags.special(tags.variableName)] },
  { name: 'syntax-inserted', tags: [tags.inserted], properties: [...baseProperties, 'background-color'] },
  { name: 'syntax-deleted', tags: [tags.deleted], properties: [...baseProperties, 'background-color'] },
  { name: 'syntax-changed', tags: [tags.changed] },
  { name: 'syntax-invalid', tags: [tags.invalid], properties: [...baseProperties, 'border-bottom'] },
];

const markdownRoles: readonly HighlightRole[] = [
  { name: 'markdown-heading', tags: [tags.heading, tags.setextHeading1, tags.setextHeading2], properties: fontProperties },
  { name: 'markdown-heading1', tags: [tags.heading1, tags.setextHeading1] },
  { name: 'markdown-heading2', tags: [tags.heading2, tags.setextHeading2] },
  { name: 'markdown-heading3', tags: [tags.heading3] },
  { name: 'markdown-heading4', tags: [tags.heading4] },
  { name: 'markdown-heading5', tags: [tags.heading5] },
  { name: 'markdown-heading6', tags: [tags.heading6] },
  { name: 'markdown-quote', tags: [tags.quote] },
  { name: 'markdown-bold', tags: [tags.strong] },
  { name: 'markdown-italic', tags: [tags.emphasis] },
  { name: 'markdown-strikethrough', tags: [tags.strikethrough] },
  { name: 'markdown-link', tags: [tags.link, tags.url], properties: [...baseProperties, 'text-underline-position'] },
  { name: 'markdown-link-destination', tags: [tags.url] },
  { name: 'markdown-inline-code', tags: [tags.inlineCode, nestedTags.InlineCode] },
  { name: 'markdown-divider', tags: [tags.contentSeparator] },
  { name: 'markdown-code-info', tags: [tags.codeInfo, nestedTags.CodeInfo] },

  // Delimiters may also carry formatting tags; their explicit colors take precedence
  { name: 'markdown-marker', tags: [tags.processingInstruction, tags.listMark, tags.quoteMark, tags.linkMark, tags.codeMark] },
  { name: 'markdown-list-marker', tags: [tags.listMark, nestedTags.ListMark] },
  { name: 'markdown-table-marker', tags: [tags.tableMark, nestedTags.TableDelimiter] },
  { name: 'markdown-quote-marker', tags: [tags.quoteMark, nestedTags.QuoteMark] },
  { name: 'markdown-link-marker', tags: [tags.linkMark, nestedTags.LinkMark] },
  { name: 'markdown-code-marker', tags: [tags.codeMark, nestedTags.CodeMark] },

  // Uniform context paint wins only when explicitly supplied
  { name: 'markdown-heading-uniform', tags: [tags.heading, tags.setextHeading1, tags.setextHeading2], properties: colorProperties },
  { name: 'markdown-quote-uniform', tags: [tags.quote], properties: colorProperties },
];

function highlighter(roles: readonly HighlightRole[], scope?: Language) {
  const matchers = roles.map(role => tagHighlighter([{ tag: role.tags, class: `cm-markedit-${role.name}` }]));
  const cache = new WeakMap<Tag, string>();

  return syntaxHighlighting({
    scope: scope === undefined ? undefined : node => node.prop(languageDataProp) === scope.data,
    style(inputTags) {
      return inputTags.map(tag => {
        let classes = cache.get(tag);
        if (classes === undefined) {
          // Match the actual tag: an ancestor's cached roles can lose combined modifiers
          classes = matchers.map(matcher => matcher.style([tag])).filter(Boolean).join(' ');
          cache.set(tag, classes);
        }

        return classes;
      }).filter(Boolean).join(' ') || null;
    },
  });
}

const variables: Record<string, Record<string, string>> = {};
for (const role of [...syntaxRoles, ...markdownRoles]) {
  const headingLevel = /^markdown-heading[1-6]$/.test(role.name);
  const fontContainer = headingLevel || role.name === 'markdown-heading' || role.name === 'markdown-quote';
  for (const property of role.properties ?? baseProperties) {
    let exclusion = role.name === 'markdown-heading-uniform'
      ? ':not(.cm-markedit-markdown-quote)'
      : '';

    // Level defaults must not override quote colors or gain priority over inline roles
    if (headingLevel && (property === 'color' || property === 'text-shadow')) {
      exclusion = ':where(:not(.cm-markedit-markdown-quote))';
    }

    // Container typography is a default, not a way to remove Markdown emphasis
    if (fontContainer && property === 'font-weight') {
      exclusion = ':where(:not(.cm-markedit-markdown-bold))';
    } else if (fontContainer && property === 'font-style') {
      exclusion = ':where(:not(.cm-markedit-markdown-italic))';
    }

    const selector = `.cm-content .cm-markedit-${role.name}${exclusion}`;
    const properties = variables[selector] ??= {};
    properties[property] = `--markedit-${role.name}-${property}`;
  }
}

export const semanticHighlighting = [
  highlighter(syntaxRoles),
  highlighter(markdownRoles, markdownLanguage),
  EditorView.theme(optionalVariableStyles(variables)),
];
