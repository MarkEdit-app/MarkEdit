import { EditorView } from '@codemirror/view';
import { HighlightStyle, TagStyle, syntaxHighlighting } from '@codemirror/language';
import { Tag, tags as defaultTags } from '@lezer/highlight';
import { StyleSpec } from 'style-mod';
import { ColorScheme, EditorColors } from './types';
import { adjustAlpha, optionalVariableStyles, createPreviewButtonImage, shadowableTextColor } from './helper';
import { isChrome } from '../common/utils';

// Extend tags by adding Markdown-specific ones
const listMark = Tag.define();
const tableMark = Tag.define(listMark);

const tags = {
  ...defaultTags,
  inlineCode: Tag.define(),
  codeInfo: Tag.define(),
  codeMark: Tag.define(),
  listMark, tableMark,
  quoteMark: Tag.define(),
  linkMark: Tag.define(),
  linkDefinition: Tag.define(),
  setextHeading1: Tag.define(),
  setextHeading2: Tag.define(),
};

// Here we define color independent theme styles,
// it's almost the built-in "baseTheme" concept in CodeMirror but provides more flexibility.
const sharedStyles: { [selector: string]: StyleSpec } = {
  // Document padding must not expand embedded editors
  '& > .cm-scroller > .cm-content': {
    paddingTop: '2px',
    paddingInlineEnd: '12px',
    paddingBottom: 'var(--typewriter-bottom-padding, 50vh)',
  },
  '.cm-content': {
    // CodeMirror uses border-left-color of cm-cursor to draw the caret,
    // we need to disable this as it draws an extra caret in macOS Sonoma.
    caretColor: 'transparent',
  },
  // Mimic the macOS Sonoma rounded caret
  '.cm-cursor, .cm-dropCursor': {
    borderLeftWidth: '2px',
    borderRadius: '1px',
  },
  // Mimic the macOS Sonoma caret breathing
  '&.cm-focused > .cm-scroller > .cm-cursorLayer': {
    animation: 'cm-blink infinite', // Remove the "steps(1)" to have fade effects
  },
  '@keyframes cm-blink': { '40%, 90%': { opacity: 1 }, '60%, 70%': { opacity: 0 } },
  '@keyframes cm-blink2': { '40%, 90%': { opacity: 1 }, '60%, 70%': { opacity: 0 } },
  '.cm-foldGutter': {
    padding: '0 4px',
    // Fade with color, not opacity: on WebKit an opacity transition promotes this to a
    // compositing layer that snaps to device pixels, leaving a seam beside the gutter (#1581)
    color: 'transparent',
    transition: 'color 0s', // See #436
    transitionDelay: '0s',
  },
  '.cm-foldGutter, .cm-foldPlaceholder': {
    // Don't use ui-monospace because ▶︎ and ••• look very big
    fontFamily: 'Menlo, monospace !important',
    // Make ▼ and ▶︎ more visually centered
    transform: 'translateY(-0.1em)',
  },
  '.cm-foldPlaceholder': {
    margin: '0 4px',
    padding: '0 4px',
    borderRadius: '3px',
    border: 'none',
  },
  '.cm-gutters': {
    borderRight: 'none',
    fontFamily: 'ui-monospace, monospace',
  },
  // '.cm-gutterElement': {
  //   boxShadow: 'inset 0px 0px 0px 1px #f00',
  // },
  '.cm-activeLineGutter': {
    backgroundColor: 'inherit',
  },
  '.cm-snippetFieldPosition': {
    borderLeft: 'none',
  },
  '.cm-tooltip-autocomplete': {
    overflow: 'auto',
    marginTop: '5px',
    borderRadius: '8px',
    maxWidth: '1280px',
  },
  '.cm-tooltip-autocomplete ul': {
    maxHeight: 'var(--tooltip-completion-max-height) !important',
    padding: '4px !important',
  },
  '.cm-tooltip-autocomplete ul li': {
    padding: '4px !important',
    lineHeight: '1.2 !important',
  },
  // Extended
  '.cm-visibleTab': (() => {
    // Chrome right now doesn't support mask-image, prefix them with -webkit- for testing purpose
    const prefix = isChrome ? '-webkit-mask' : 'mask';
    const attributes: { [key: string]: string } = {};
    attributes[`${prefix}-image`] = 'url(\'data:image/svg+xml,<svg xmlns="http://www.w3.org/2000/svg" width="200" height="20"><path stroke="%23888" stroke-width="1.2" fill="none" stroke-linecap="round" stroke-linejoin="round" d="M190.5 5l6 5m-6 5l6-5M1 10h195"/></svg>\')';
    attributes[`${prefix}-size`] = 'auto 100%';
    attributes[`${prefix}-position`] = 'right 90%';
    attributes[`${prefix}-repeat`] = 'no-repeat';
    return attributes;
  })(),
  '.cm-visibleSpace::before, .cm-visibleLineBreak::before': {
    content: 'attr(content)',
    position: 'absolute',
    pointerEvents: 'none',
  },
  '.cm-md-monospace, .cm-md-monospace *, .cm-md-codeBlock *, .cm-md-table *': {
    fontFamily: 'var(--markedit-monospace-font-family, ui-monospace, monospace)',
  },
  '.cm-md-inlineCodeStart': {
    borderStartStartRadius: '3px',
    borderEndStartRadius: '3px',
  },
  '.cm-md-inlineCodeEnd': {
    borderStartEndRadius: '3px',
    borderEndEndRadius: '3px',
  },
  '.cm-md-tableMark': {
    fontWeight: '500',
  },
};

// Here we define color independent highlight styles
const sharedHighlights = [
  { tag: tags.strong, fontWeight: 'bolder' },
  { tag: [tags.emphasis, tags.quote], fontStyle: 'italic' },
  { tag: tags.strikethrough, textDecoration: 'line-through' },
  { tag: tags.link, textDecoration: 'underline' },
  { tag: tags.monospace, fontFamily: 'var(--markedit-monospace-font-family, ui-monospace, monospace)' },
];

function buildTheme(colors: EditorColors, scheme?: ColorScheme) {
  const text = `var(--markedit-editor-color, ${colors.text})`;
  const background = `var(--markedit-editor-background-color, ${colors.background})`;
  const completionTint = scheme === 'dark' ? '#ffffff08' : '#00000008';
  const completionBackground = (color: string) =>
    `linear-gradient(${completionTint}, ${completionTint}), ${adjustAlpha(color, 0.85)}`;
  const completionSelectedBackground = scheme === 'dark'
    ? `linear-gradient(#ffffff24, #ffffff24), ${background}` : background;

  const completionMatch = shadowableTextColor(colors.accent);
  const selectedInvisibles = `var(--markedit-invisibles-selected-color, var(--markedit-invisibles-selected-fallback-color, ${adjustAlpha(colors.text, 0.6)}))`;
  const selectedSearchBackground = 'var(--markedit-search-match-selected-background-color, #ffff00)';

  const specs: { [key: string]: StyleSpec } = {
    // Root
    '&': {
      color: text,
      backgroundColor: background,
    },
    '.cm-cursor, .cm-dropCursor': {
      borderLeftColor: `var(--markedit-caret-color, ${colors.caret})`,
    },
    // Selection
    '&.cm-focused .cm-selectionBackground, .cm-selectionBackground, .cm-content ::selection': {
      backgroundColor: `var(--markedit-selection-background-color, ${colors.selection}) !important`, // #180 !important is needed by macOS 14 sdk
    },
    // Brackets
    '&.cm-focused .cm-matchingBracket': {
      backgroundColor: `var(--markedit-bracket-match-background-color, ${colors.matchingBracket})`,
      boxShadow: `var(--markedit-bracket-match-box-shadow, ${buildInnerBorder(1.5, colors.bracketBorder)})`,
    },
    '&.cm-focused .cm-nonmatchingBracket': {
      // Suppress CodeMirror's default red tint
      backgroundColor: 'transparent',
    },
    // Gutters
    '.cm-gutters': {
      color: `var(--markedit-gutter-color, ${colors.lineNumber})`,
      backgroundColor: `var(--markedit-gutter-background-color, ${background})`,
    },
    '.cm-lineNumbers > .cm-activeLineGutter': {
      color: `var(--markedit-gutter-active-color, ${text})`,
      backgroundColor: 'var(--markedit-gutter-active-background-color, inherit)',
    },
    // Handle of code folding
    '.cm-foldGutter.cm-gutterHover, .cm-foldPlaceholder': {
      color: `var(--markedit-fold-color, ${adjustAlpha(colors.text, 0.4)})`,
    },
    '.cm-foldPlaceholder': {
      backgroundColor: `var(--markedit-fold-placeholder-background-color, ${colors.lighterBackground})`,
    },
    // Search
    '.cm-searchMatch': {
      backgroundColor: `var(--markedit-search-match-background-color, ${colors.searchMatch})`,
    },
    '.cm-searchMatch.cm-searchMatch-selected': {
      borderRadius: '2px',
      boxShadow: `var(--markedit-search-match-selected-box-shadow, 0px 0px 0px 2px ${selectedSearchBackground}, 0px 0px 3px 2px rgba(0, 0, 0, 0.4))`,
    },
    '.cm-searchMatch-selected, .cm-searchMatch-selected *': {
      color: 'var(--markedit-search-match-selected-color, #000000) !important',
      backgroundColor: `${selectedSearchBackground} !important`,
    },
    '.cm-selectionMatch': {
      backgroundColor: `var(--markedit-selection-match-background-color, ${colors.selectionHighlight})`,
    },
    // Autocomplete
    '.cm-tooltip-autocomplete': {
      border: `1px solid var(--markedit-completion-border-color, ${adjustAlpha(colors.text, 0.2)})`,
      background: `var(--markedit-completion-background, ${completionBackground(colors.background)})`,
      backdropFilter: 'blur(16px) saturate(70%)',
      boxShadow: '0 4px 16px rgba(0, 0, 0, 0.16)',
    },
    '.cm-tooltip-autocomplete ul li[aria-selected]': {
      color: `var(--markedit-completion-selected-color, ${text})`,
      background: `var(--markedit-completion-selected-background, ${completionSelectedBackground})`,
      borderRadius: '6px',
      boxShadow: '0 1px 4px rgba(0, 0, 0, 0.12)',
    },
    '.cm-tooltip-autocomplete ul li': {
      color: text,
    },
    '.cm-completionMatchedText': {
      fontWeight: '500',
      textDecoration: 'none',
      color: `var(--markedit-completion-match-color, ${completionMatch.color})`,
      textShadow: `var(--markedit-completion-match-text-shadow, ${completionMatch['text-shadow']})`,
    },
    // Control characters
    '.cm-specialChar': {
      color: '#ffffff',
      backgroundColor: '#960000',
    },
    // Extended
    '.cm-visibleTab': {
      backgroundColor: `var(--markedit-invisibles-color, ${colors.visibleSpace})`,
    },
    '.cm-visibleSpace::before, .cm-visibleLineBreak::before': {
      color: `var(--markedit-invisibles-color, ${colors.visibleSpace})`,
    },
    '.cm-selectedVisible .cm-visibleTab': {
      backgroundColor: selectedInvisibles,
    },
    '.cm-selectedVisible .cm-visibleSpace::before, .cm-selectedVisible .cm-visibleLineBreak::before': {
      color: selectedInvisibles,
    },
    '.cm-md-activeIndicator': {
      background: `var(--markedit-line-active-background-color, ${colors.activeLine})`,
      boxShadow: `var(--markedit-line-active-box-shadow, ${buildInnerBorder(2.5, colors.lineBorder)})`,
    },
    '.cm-md-inlineCode': {
      backgroundColor: `var(--markedit-markdown-inline-code-background-color, ${colors.lighterBackground})`,
    },
    '.cm-md-previewButton': {
      backgroundImage: createPreviewButtonImage(colors.comment),
    },
    // Derive neutral UI colors only when the editor explicitly overrides them
    '@container style(--markedit-editor-background-color)': {
      '.cm-tooltip-autocomplete': {
        background: `var(--markedit-completion-background, ${completionBackground(background)})`,
      },
    },
    '@container style(--markedit-editor-color)': {
      '.cm-tooltip-autocomplete': {
        borderColor: `var(--markedit-completion-border-color, ${adjustAlpha(text, 0.2)})`,
      },
      '.cm-foldGutter.cm-gutterHover, .cm-foldPlaceholder': {
        color: `var(--markedit-fold-color, ${adjustAlpha(text, 0.4)})`,
      },
      // Let pseudo-elements inherit the derived tint rather than query it themselves
      '.cm-selectedVisible': {
        '--markedit-invisibles-selected-fallback-color': adjustAlpha(text, 0.6),
      },
    },
  };

  const combined = { ...sharedStyles };
  const keys = Object.keys(specs);

  // Create styles by merging two style sheets
  for (const key of keys) {
    const existing = combined[key] as StyleSpec | undefined;
    if (existing !== undefined) {
      combined[key] = { ...existing, ...specs[key] };
    } else {
      combined[key] = specs[key];
    }
  }

  return EditorView.theme({
    ...combined,
    ...optionalVariableStyles({
      // Inside @supports, style-mod expands & against the at-rule, not the editor
      '.cm-content .cm-line :is(.cm-matchingBracket, .cm-matchingBracket *):where(.cm-focused *)': {
        color: '--markedit-bracket-match-color',
      },
      '.cm-matchingBracket:where(.cm-focused *)': {
        outline: '--markedit-bracket-match-outline',
      },
      '.cm-searchMatch:not(.cm-searchMatch-selected)': {
        outline: '--markedit-search-match-outline',
      },
      '.cm-content .cm-line .cm-searchMatch:not(.cm-searchMatch-selected), .cm-content .cm-line .cm-searchMatch:not(.cm-searchMatch-selected) *': {
        color: '--markedit-search-match-color',
      },
      '.cm-content .cm-line .cm-selectionMatch, .cm-content .cm-line .cm-selectionMatch *': {
        color: '--markedit-selection-match-color',
      },
      '.cm-md-codeBlockBackground': {
        'background-color': '--markedit-markdown-code-block-background-color',
      },
      '.cm-md-frontMatterBackground': {
        'background-color': '--markedit-markdown-frontmatter-background-color',
      },
      '.cm-md-tableBackground': {
        'background-color': '--markedit-markdown-table-background-color',
      },
      '.cm-content .cm-line .cm-md-taskMarker, .cm-content .cm-line .cm-md-taskMarker *': {
        color: '--markedit-markdown-task-marker-color',
        'text-shadow': '--markedit-markdown-task-marker-text-shadow',
      },
    }),
  }, { dark: scheme === 'dark' });
}

function buildHighlight(colors: EditorColors, specs: readonly TagStyle[], scheme?: ColorScheme) {
  const style = HighlightStyle.define([
    ...[
      {
        tag: [
          tags.typeName, tags.attributeName, tags.annotation, tags.namespace, tags.self, tags.changed,
          tags.atom, tags.bool, tags.number,
          tags.contentSeparator, tags.special(tags.variableName),
        ],
        ...shadowableTextColor(colors.accent),
      },
      {
        tag: [
          tags.name, tags.character, tags.labelName,
          tags.separator, tags.processingInstruction, tags.definition(tags.name),
        ],
        ...shadowableTextColor(colors.text),
      },
      { tag: tags.invalid, color: '#ff0000' },
    ],
    ...sharedHighlights, ...specs,
  ], { themeType: scheme });

  return syntaxHighlighting(style);
}

/**
 * Please use box-shadow to create inner borders.
 */
function buildInnerBorder(width: number, color?: string) {
  return color !== undefined ? `inset 0px 0px 0px ${width}px ${color}` : 'none';
}

export { buildTheme, buildHighlight, tags };
