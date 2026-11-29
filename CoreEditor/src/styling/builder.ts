import { EditorView } from '@codemirror/view';
import { HighlightStyle, TagStyle, syntaxHighlighting } from '@codemirror/language';
import { Tag, tags as defaultTags } from '@lezer/highlight';
import { StyleSpec } from 'style-mod';
import { ColorScheme, EditorColors } from './types';
import { adjustAlpha, optionalVariableStyles, shadowableTextColor } from './helper';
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
    paddingRight: '12px',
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
    backgroundColor: 'var(--markedit-gutter-active-background-color, inherit)',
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
    borderTopLeftRadius: '3px',
    borderBottomLeftRadius: '3px',
  },
  '.cm-md-inlineCodeEnd': {
    borderTopRightRadius: '3px',
    borderBottomRightRadius: '3px',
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
  const completionBackground = scheme === 'dark'
    ? `linear-gradient(#ffffff08, #ffffff08), ${adjustAlpha(colors.background, 0.85)}`
    : `linear-gradient(#00000008, #00000008), ${adjustAlpha(colors.background, 0.85)}`;
  const completionSelectedBackground = scheme === 'dark'
    ? `linear-gradient(#ffffff24, #ffffff24), ${background}` : background;

  const completionMatch = shadowableTextColor(colors.accent);
  const selectedInvisibles = `var(--markedit-invisibles-selected-color, ${adjustAlpha(colors.text, 0.6)})`;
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
    '&.cm-focused .cm-matchingBracket, &.cm-focused .cm-nonmatchingBracket': {
      backgroundColor: `var(--markedit-bracket-match-background-color, ${colors.matchingBracket})`,
      boxShadow: `var(--markedit-bracket-match-box-shadow, ${buildInnerBorder(1.5, colors.bracketBorder)})`,
    },
    // Gutters
    '.cm-gutters': {
      color: `var(--markedit-gutter-color, ${colors.lineNumber})`,
      backgroundColor: `var(--markedit-gutter-background-color, ${background})`,
    },
    '.cm-lineNumbers > .cm-activeLineGutter': {
      color: `var(--markedit-gutter-active-color, ${text})`,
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
      background: `var(--markedit-completion-background, ${completionBackground})`,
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
      backgroundImage: (() => {
        const strokeColor = `%23${colors.comment.substring(1)}`; // %23 -> #
        const strokeWidth = '1.5';
        return `url('data:image/svg+xml,<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M2.42012 12.7132C2.28394 12.4975 2.21584 12.3897 2.17772 12.2234C2.14909 12.0985 2.14909 11.9015 2.17772 11.7766C2.21584 11.6103 2.28394 11.5025 2.42012 11.2868C3.54553 9.50484 6.8954 5 12.0004 5C17.1054 5 20.4553 9.50484 21.5807 11.2868C21.7169 11.5025 21.785 11.6103 21.8231 11.7766C21.8517 11.9015 21.8517 12.0985 21.8231 12.2234C21.785 12.3897 21.7169 12.4975 21.5807 12.7132C20.4553 14.4952 17.1054 19 12.0004 19C6.8954 19 3.54553 14.4952 2.42012 12.7132Z" stroke="${strokeColor}" stroke-width="${strokeWidth}"/><path d="M12.0004 15C13.6573 15 15.0004 13.6569 15.0004 12C15.0004 10.3431 13.6573 9 12.0004 9C10.3435 9 9.0004 10.3431 9.0004 12C9.0004 13.6569 10.3435 15 12.0004 15Z" stroke="${strokeColor}" stroke-width="${strokeWidth}"/></svg>')`;
      })(),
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
      // Match foregrounds must beat syntax colors on the same token
      '.cm-content .cm-line .cm-matchingBracket, .cm-content .cm-line .cm-matchingBracket *': {
        color: '--markedit-bracket-match-color',
      },
      '.cm-matchingBracket': {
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
      // Use translucent block tints: opaque backgrounds cover the selection layer
      '.cm-md-codeBlockWrapper': {
        'background-color': '--markedit-markdown-code-block-background-color',
      },
      '.cm-md-frontMatterWrapper': {
        'background-color': '--markedit-markdown-frontmatter-background-color',
      },
      '.cm-md-tableWrapper': {
        'background-color': '--markedit-markdown-table-background-color',
      },
      '.cm-content .cm-line .cm-md-taskMarker, .cm-content .cm-line .cm-md-taskMarker *': {
        color: '--markedit-markdown-task-marker-color',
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
