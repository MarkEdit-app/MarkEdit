import { BlockWrapper, Decoration, DOMEventHandlers, EditorView, ViewPlugin } from '@codemirror/view';
import { Range, RangeSet } from '@codemirror/state';
import { tryGetEditor } from '../common/utils';
import type { StyleSpec } from 'style-mod';

export function getLayerOrigin(view: EditorView) {
  const scroller = view.scrollDOM;
  const bounds = scroller.getBoundingClientRect();

  // WebKit excludes the left-hand RTL scrollbar from clientLeft
  const left = getComputedStyle(scroller).direction === 'rtl'
    ? bounds.right - scroller.clientWidth * view.scaleX
    : bounds.left + scroller.clientLeft * view.scaleX;

  return {
    left: left - scroller.scrollLeft * view.scaleX,
    top: bounds.top + (scroller.clientTop - scroller.scrollTop) * view.scaleY,
  };
}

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
  let color = inputColor;
  if (color === undefined) {
    const editor = tryGetEditor();
    if (editor === null) {
      return;
    }

    color = getComputedStyle(editor.dom).backgroundColor;
  }

  const match = color.match(/rgba?\(\s*(\d+),\s*(\d+),\s*(\d+)(?:,\s*(\d*\.?\d+))?\s*\)/);
  if (match === null) {
    const srgbColor = convertToSRGB(color);
    if (srgbColor !== undefined) {
      return window.nativeModules.core.notifyBackgroundColorDidChange(srgbColor);
    }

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

export function createPreviewButtonImage(color: string) {
  const strokeColor = encodeURIComponent(color);
  const strokeWidth = '1.5';
  return `url('data:image/svg+xml,<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M2.42012 12.7132C2.28394 12.4975 2.21584 12.3897 2.17772 12.2234C2.14909 12.0985 2.14909 11.9015 2.17772 11.7766C2.21584 11.6103 2.28394 11.5025 2.42012 11.2868C3.54553 9.50484 6.8954 5 12.0004 5C17.1054 5 20.4553 9.50484 21.5807 11.2868C21.7169 11.5025 21.785 11.6103 21.8231 11.7766C21.8517 11.9015 21.8517 12.0985 21.8231 12.2234C21.785 12.3897 21.7169 12.4975 21.5807 12.7132C20.4553 14.4952 17.1054 19 12.0004 19C6.8954 19 3.54553 14.4952 2.42012 12.7132Z" stroke="${strokeColor}" stroke-width="${strokeWidth}"/><path d="M12.0004 15C13.6573 15 15.0004 13.6569 15.0004 12C15.0004 10.3431 13.6573 9 12.0004 9C10.3435 9 9.0004 10.3431 9.0004 12C9.0004 13.6569 10.3435 15 12.0004 15Z" stroke="${strokeColor}" stroke-width="${strokeWidth}"/></svg>')`;
}

function convertToSRGB(color: string): { color: CodeGen_Int; alpha: number } | undefined {
  if (color.includes('var(')) {
    return undefined;
  }

  const probe = document.createElement('span');
  probe.style.display = 'none';
  probe.style.setProperty('color', `color(from ${color} srgb r g b)`, 'important');
  if (probe.style.color === '') {
    return undefined;
  }

  document.body.appendChild(probe);
  try {
    const match = getComputedStyle(probe).color.match(/^color\(srgb\s+(.+)\)$/);
    if (match === null) {
      return undefined;
    }

    const parts = match[1].split('/');
    const component = (value: string) => value.trim() === 'none' ? 0 : Number(value);
    const channels = parts[0].trim().split(/\s+/).map(component);
    const alpha = parts.length > 1 ? component(parts[1]) : 1;
    if (parts.length > 2 || channels.length !== 3 || !channels.every(Number.isFinite) || !Number.isFinite(alpha) || alpha < 0 || alpha > 1) {
      return undefined;
    }

    // The native bridge accepts 8-bit sRGB; clip out-of-gamut channels without quantizing alpha
    const code = channels.reduce((value, channel) => (
      value * 256 + Math.round(Math.min(1, Math.max(0, channel)) * 255)
    ), 0) as CodeGen_Int;
    return { color: code, alpha };
  } finally {
    probe.remove();
  }
}
