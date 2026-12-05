import { EditorView } from '@codemirror/view';
import { loadTheme } from '../../src/styling/themes';
import { notifyBackgroundColor } from '../../src/styling/helper';

export function runBackgroundColor() {
  const previousEditor = window.editor;
  const nativeModules = Object.getOwnPropertyDescriptor(window, 'nativeModules');
  const view = new EditorView({ parent: document.body, extensions: loadTheme('github-light').extension });
  window.editor = view;
  const reports: { color: number; alpha: number }[] = [];

  try {
    Object.defineProperty(window, 'nativeModules', {
      configurable: true,
      value: { core: { notifyBackgroundColorDidChange: (value: { color: number; alpha: number }) => reports.push(value) } },
    });

    const equal = (expected: { color: number; alpha: number }, label: string) => {
      const actual = reports.at(-1);
      if (actual?.color !== expected.color || actual.alpha !== expected.alpha) {
        throw new Error(`${label}: expected ${JSON.stringify(expected)}, received ${JSON.stringify(actual)}`);
      }
    };

    notifyBackgroundColor();
    equal({ color: 0xffffff, alpha: 1 }, 'native initial background');

    for (const [value, color, alpha] of [
      ['#123456', 0x123456, 1],
      ['rgb(171, 205, 239)', 0xabcdef, 1],
      ['rgba(18, 52, 86, 0.5)', 0x123456, 0.5],
      ['rgba(255, 255, 255, 0)', 0xffffff, 0],
      ['color(srgb 0.2 0.4 0.6)', 0x336699, 1],
      ['color(srgb 1 1 1 / 0)', 0xffffff, 0],
      ['color(display-p3 0.3 0.5 0.2 / 0.001)', 0x398125, 0.001],
      ['oklch(60% 0.1 30 / 0.12345)', 0xb4685c, 0.12345],
      ['color(srgb 1.2 -0.1 0.5)', 0xff0080, 1],
      ['color(srgb 1 0 0 / none)', 0xff0000, 0],
      ['color-mix(in srgb, #123456 40%, transparent)', 0x123456, 0.4],
    ] as const) {
      view.dom.style.setProperty('--markedit-editor-background-color', value);
      const childCount = document.body.childElementCount;
      notifyBackgroundColor();
      equal({ color, alpha }, `native CSS background: ${value}`);

      if (document.body.childElementCount !== childCount) {
        throw new Error(`Background conversion leaked a probe: ${value}`);
      }
    }

    const reportCount = reports.length;
    const errors: unknown[][] = [];
    const originalError = console.error;

    try {
      console.error = (...args: unknown[]) => errors.push(args);
      notifyBackgroundColor('not-a-color');
      notifyBackgroundColor('var(--markedit-editor-background-color)');
    } finally {
      console.error = originalError;
    }

    if (reports.length !== reportCount || errors.length !== 2) {
      throw new Error('Invalid background colors must report errors without notifying native code');
    }

    view.dom.style.removeProperty('--markedit-editor-background-color');
    notifyBackgroundColor();
    equal({ color: 0xffffff, alpha: 1 }, 'native background restoration');
  } finally {
    view.destroy();
    view.dom.remove();
    window.editor = previousEditor;

    if (nativeModules === undefined) {
      Reflect.deleteProperty(window, 'nativeModules');
    } else {
      Object.defineProperty(window, 'nativeModules', nativeModules);
    }
  }
}
