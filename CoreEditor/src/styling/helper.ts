import { BlockWrapper, Decoration, DOMEventHandlers, EditorView, ViewPlugin } from '@codemirror/view';
import { Range, RangeSet } from '@codemirror/state';
import type { StyleSpec } from 'style-mod';

export function optionalVariableStyles(variables: Record<string, Record<string, string>>): Record<string, StyleSpec> {
  const tokenStyles: Record<string, StyleSpec> = {};
  const ancestorStyles: Record<string, StyleSpec> = {};
  for (const [selector, properties] of Object.entries(variables)) {
    const declarations: StyleSpec = {};
    for (const [property, variable] of Object.entries(properties)) {
      // Unlike inherit/revert, revert-rule preserves the other author rules when unset
      declarations[property] = `var(${variable}, revert-rule)`;

      // Older WebKit needs ancestor-scoped activation to preserve absent declarations
      const query = ancestorStyles[`@container style(${variable})`] ??= {};
      query[selector] = { [property]: `var(${variable})` };
    }

    tokenStyles[selector] = declarations;
  }

  return {
    '@supports (color: revert-rule)': tokenStyles,
    '@supports not (color: revert-rule)': ancestorStyles,
  };
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function createBlockPlugin(builder: () => RangeSet<BlockWrapper>, eventHandlers?: DOMEventHandlers<any>) {
  return ViewPlugin.fromClass(class {}, {
    provide: () => EditorView.blockWrappers.of(editor => {
      window.editor = editor;
      try {
        return builder();
      } catch (error) {
        console.error(error);
        return RangeSet.empty;
      }
    }),
    eventHandlers,
  });
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function createDecoPlugin(builder: () => RangeSet<Decoration>, eventHandlers?: DOMEventHandlers<any>) {
  return ViewPlugin.fromClass(class {}, {
    provide: () => EditorView.decorations.of(editor => {
      window.editor = editor;
      try {
        return builder();
      } catch (error) {
        console.error(error);
        return Decoration.none;
      }
    }),
    eventHandlers,
  });
}

/**
 * Get line deco ranges for a text range, which can be multiple lines.
 */
export function lineDecoRanges(from: number, to: number, className: string, attributes?: { [key: string]: string }) {
  const doc = window.editor.state.doc;
  const decos: Range<Decoration>[] = [];
  const start = doc.lineAt(from).number;
  const end = doc.lineAt(to).number;

  // Generate the range for each line
  for (let index = start; index <= end; ++index) {
    const line = doc.line(index);
    const deco = Decoration.line({ class: className, attributes });
    decos.push(deco.range(line.from, line.from));
  }

  // Ranges are already sorted
  return decos;
}

export function updateStyleSheet(element: HTMLStyleElement | null, update: (style: CSSStyleDeclaration, rule: CSSStyleRule) => void) {
  const rules = element?.sheet?.cssRules;
  if (rules === undefined) {
    return;
  }

  for (let index = 0; index < rules.length; ++index) {
    const rule = rules[index] as CSSStyleRule;
    update(rule.style as CSSStyleDeclaration, rule);
  }
}

/**
 * Returns a css style in { 'color': foo, 'text-shadow': bar } format from a css string like "color: foo; text-shadow: bar".
 *
 * Note that, the input string must exactly follow the format, this is not an error-tolerant approach.
 */
export function shadowableTextColor(input: string) {
  if (!input.includes('; ')) {
    return { 'color': input, 'text-shadow': 'none' };
  }

  const style: { [key: string]: string } = {};
  return input.split('; ').reduce((acc, cur) => {
    const parts = cur.split(': ');
    acc[parts[0]] = parts[1];
    return acc;
  }, style);
}

export function adjustAlpha(color: string, alpha: number) {
  const match = color.match(/^#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/i);
  if (match === null) {
    return `color-mix(in srgb, ${color} ${alpha * 100}%, transparent)`;
  }

  let hex = match[1];
  if (hex.length <= 4) {
    hex = [...hex].map(value => value.repeat(2)).join('');
  }

  const rgb = hex.slice(0, 6);
  const existingAlpha = hex.length === 8 ? parseInt(hex.slice(6), 16) / 255 : 1;
  const resultAlpha = Math.round(existingAlpha * alpha * 255).toString(16).padStart(2, '0');
  return `#${rgb}${resultAlpha}`;
}

export function notifyBackgroundColor(inputColor?: string) {
  const color = inputColor ?? getComputedStyle(window.editor.dom).backgroundColor;
  const match = color.match(/rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)(?:,\s*(\d*\.?\d+))?\s*\)/);
  if (match === null) {
    return console.error(`Invalid background color: ${color}`);
  }

  const toHex = (value: string) => parseInt(value).toString(16).padStart(2, '0');
  const red = toHex(match[1]), green = toHex(match[2]), blue = toHex(match[3]);

  // Change it back to number because we only have parsers to handle numbers in native
  const code = parseInt(`${red}${green}${blue}`, 16) as CodeGen_Int;
  // eslint-disable-next-line @typescript-eslint/no-unnecessary-condition
  const alpha = parseFloat(match[4] ?? '1.0');

  window.nativeModules.core.notifyBackgroundColorDidChange({
    color: code,
    alpha,
  });
}
