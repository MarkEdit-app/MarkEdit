import { EditorView } from '@codemirror/view';
import { Language, languageDataProp, syntaxHighlighting } from '@codemirror/language';
import { markdownLanguage } from '@codemirror/lang-markdown';
import { Tag, tagHighlighter } from '@lezer/highlight';
import { tags } from './builder';
import { nestedMarkdownTags as nestedTags } from './markdownTags';
import { optionalVariableStyles } from './helper';

const baseProperties = ['color', 'text-shadow'] as const;

interface HighlightRole {
  name: `syntax-${string}` | `markdown-${string}`;
  tags: readonly Tag[];
  properties?: readonly (typeof baseProperties[number] | 'font-weight' | 'font-style' | 'text-underline-position' | 'border-bottom')[];
}

// General roles precede more specific roles, which win when both are customized
const syntaxRoles: readonly HighlightRole[] = [
  { name: 'syntax-name', tags: [tags.name] },
  { name: 'syntax-name-definition', tags: [tags.definition(tags.name)] },
  { name: 'syntax-literal', tags: [tags.literal] },
  { name: 'syntax-meta', tags: [tags.meta], properties: [...baseProperties, 'font-style'] },
  { name: 'syntax-processing-instruction', tags: [tags.processingInstruction] },
  { name: 'syntax-comment', tags: [tags.comment] },
  { name: 'syntax-keyword', tags: [tags.keyword, tags.modifier], properties: [...baseProperties, 'font-weight'] },
  { name: 'syntax-keyword-definition', tags: [tags.definitionKeyword], properties: [...baseProperties, 'font-weight'] },
  { name: 'syntax-keyword-modifier', tags: [tags.modifier], properties: [...baseProperties, 'font-weight'] },
  { name: 'syntax-self', tags: [tags.self], properties: [...baseProperties, 'font-weight'] },
  { name: 'syntax-null', tags: [tags.null], properties: [...baseProperties, 'font-weight'] },
  { name: 'syntax-operator', tags: [tags.operator, tags.operatorKeyword] },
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
  { name: 'syntax-inserted', tags: [tags.inserted] },
  { name: 'syntax-deleted', tags: [tags.deleted] },
  { name: 'syntax-changed', tags: [tags.changed] },
  { name: 'syntax-invalid', tags: [tags.invalid], properties: [...baseProperties, 'border-bottom'] },
];

const markdownRoles: readonly HighlightRole[] = [
  { name: 'markdown-heading', tags: [tags.heading, tags.setextHeading1, tags.setextHeading2], properties: ['font-weight'] },
  { name: 'markdown-quote', tags: [tags.quote] },
  { name: 'markdown-bold', tags: [tags.strong], properties: [...baseProperties, 'font-weight'] },
  { name: 'markdown-italic', tags: [tags.emphasis], properties: [...baseProperties, 'font-style'] },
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
  { name: 'markdown-heading-uniform', tags: [tags.heading, tags.setextHeading1, tags.setextHeading2] },
  { name: 'markdown-quote-uniform', tags: [tags.quote] },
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
  const exclusion = role.name === 'markdown-heading-uniform' ? ':not(.cm-markedit-markdown-quote)' : '';
  const selector = `.cm-content .cm-markedit-${role.name}${exclusion}`;
  variables[selector] = Object.fromEntries((role.properties ?? baseProperties).map(property => [
    property, `--markedit-${role.name}-${property}`,
  ]));
}

export const semanticHighlighting = [
  highlighter(syntaxRoles),
  highlighter(markdownRoles, markdownLanguage),
  EditorView.theme(optionalVariableStyles(variables)),
];
