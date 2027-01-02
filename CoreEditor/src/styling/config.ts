import { EditorView } from '@codemirror/view';
import { EditorColors, EditorTheme } from './types';
import { Config, WebFontFace, InvisiblesBehavior } from '../config';
import { globalState, editingState, styleSheets } from '../common/store';
import { observeGuttersWidth, adjustGutterPositions } from '../modules/lines';
import { refreshEditFocus } from '../modules/selection';
import { gutterExtensions } from './nodes/gutter';
import { invisiblesExtension } from './nodes/invisible';
import { lineIndicatorLayer } from './nodes/line';
import { selectedLinesDecoration } from './nodes/selection';
import { calculateFontSize } from './nodes/heading';
import { shadowableTextColor, updateStyleSheet } from './helper';
import { tryGetEditor, afterDomUpdate, isMotionReduced } from '../common/utils';

/**
 * Style sheets that can be changed dynamically.
 *
 * Generally, we can either disable them or update css rules inside them.
 */
export default interface StyleSheets {
  accentColor?: HTMLStyleElement;
  fontFace?: HTMLStyleElement;
  fontSize?: HTMLStyleElement;
  typewriterMode?: HTMLStyleElement;
  focusMode?: HTMLStyleElement;
  lineHeight?: HTMLStyleElement;
  taskMarker?: HTMLStyleElement;
  userStyles?: HTMLStyleElement;
}

export function setUp(config: Config, colors: EditorColors) {
  setUserStyles(config.userStyles ?? '');
  setEditorColors(colors);
  setFontFace(config.fontFace);
  setFontSize(config.fontSize);
  setTypewriterMode(config.typewriterMode);
  updateFocusModeStyle(config.focusMode);
  setLineHeight(config.lineHeight);
  setOverscrollBehavior(config.lineWrapping);

  if (config.showLineNumbers) {
    // Delay because when the window is resizing, the mouse can enter and leave gutters rapidly
    setTimeout(enableGutterHoverEffects, 500);
    enableGuttersObserver();
  }
}

export function setTheme(theme: EditorTheme) {
  tryGetEditor()?.dispatch({
    effects: window.dynamics.theme.reconfigure(theme.extension),
  });

  setEditorColors(theme.colors);
}

export function setUserStyles(css: string) {
  if (styleSheets.userStyles === undefined) {
    styleSheets.userStyles = createStyleSheet(css);
  } else if (styleSheets.userStyles.textContent !== css) {
    styleSheets.userStyles.textContent = css;
  }
}

export function setFontFace(fontFace: WebFontFace) {
  if (styleSheets.fontFace === undefined) {
    styleSheets.fontFace = createStyleSheet(`
      .cm-content, .cm-tooltip-autocomplete * { font-family: var(--markedit-editor-font-family); }
    `);
  }

  updateStyleSheet(styleSheets.fontFace, style => {
    style.fontWeight = fontFace.weight ?? '';
    style.fontStyle = fontFace.style ?? '';
  });

  const fallbacks = [
    'ui-monospace',
    'monospace',
    'Menlo',
    'system-ui',
    'Helvetica',
    'Arial',
    'sans-serif',
  ];

  // The desired family goes first, followed by the fallbacks minus a possible duplicate
  const fontFamilies = [
    fontFace.family,
    ...fallbacks.filter(family => family !== fontFace.family),
  ];

  document.documentElement.style.setProperty(
    '--markedit-editor-font-family',
    fontFamilies.join(', '),
  );
}

export function setFontSize(fontSize: number) {
  if (styleSheets.fontSize === undefined) {
    const h = (level: number): string => {
      const cls = `.cm-md-heading${level}`;
      return `${cls}, *:has(> ${cls}) { font-size: var(--markedit-markdown-heading${level}-font-size); }`;
    };

    styleSheets.fontSize = createStyleSheet(`
      .cm-editor { font-size: var(--markedit-editor-font-size); }
      .cm-foldPlaceholder { font-size: var(--markedit-fold-placeholder-font-size); }
      ${[h(1), h(2), h(3), h(4), h(5), h(6)].join('\n')}
    `);
  }

  const style = document.documentElement.style;
  style.setProperty('--markedit-editor-font-size', `${calculateFontSize(fontSize, 0)}px`);
  style.setProperty('--markedit-fold-placeholder-font-size', `${fontSize - 4}px`);

  for (let level = 1; level <= 6; ++level) {
    style.setProperty(`--markedit-markdown-heading${level}-font-size`, `${calculateFontSize(fontSize, level)}px`);
  }
}

export function setShowLineNumbers(enabled: boolean) {
  tryGetEditor()?.dispatch({
    effects: window.dynamics.gutters?.reconfigure(enabled ? gutterExtensions : []),
  });

  if (enabled) {
    enableGutterHoverEffects();
    enableGuttersObserver();
  }
}

export function setShowActiveLineIndicator(enabled: boolean) {
  tryGetEditor()?.dispatch({
    effects: window.dynamics.activeLine?.reconfigure(enabled ? lineIndicatorLayer : []),
  });
}

export function setInvisiblesBehavior(behavior: InvisiblesBehavior) {
  const hasSelection = editingState.hasSelection;
  tryGetEditor()?.dispatch({
    effects: window.dynamics.invisibles?.reconfigure(invisiblesExtension(behavior, hasSelection)),
  });
}

export function setTypewriterMode(enabled: boolean) {
  if (styleSheets.typewriterMode === undefined) {
    styleSheets.typewriterMode = createStyleSheet(`
      .cm-editor:not(.cm-editor .cm-editor) > .cm-scroller > .cm-content {
        padding-top: var(--typewriter-top-padding, 50vh) !important;
      }
    `, false);
  }

  styleSheets.typewriterMode.disabled = !enabled;
}

export function setFocusMode(enabled: boolean) {
  tryGetEditor()?.dispatch({
    effects: window.dynamics.selectedLines?.reconfigure(enabled ? selectedLinesDecoration : []),
  });

  updateFocusModeStyle(enabled);
}

export function setLineWrapping(enabled: boolean) {
  tryGetEditor()?.dispatch({
    effects: window.dynamics.lineWrapping?.reconfigure(enabled ? EditorView.lineWrapping : []),
  });

  setOverscrollBehavior(enabled);
}

export function setLineHeight(lineHeight: number) {
  if (styleSheets.lineHeight === undefined) {
    styleSheets.lineHeight = createStyleSheet(`
      .cm-line, .cm-gutterElement { line-height: var(--markedit-editor-line-height); }
    `);
  }

  // Prefer numbers (like 1.5) over percentages (like 150%), see https://developer.mozilla.org/en-US/docs/Web/CSS/line-height#number
  document.documentElement.style.setProperty('--markedit-editor-line-height', `${lineHeight}`);
}

export function setTaskMarkerStyle(enabled: boolean) {
  if (styleSheets.taskMarker === undefined) {
    styleSheets.taskMarker = createStyleSheet('.cm-md-taskMarker { cursor: default }');
  }

  styleSheets.taskMarker.disabled = !enabled;
}

export function setGutterHovered(hovered: boolean) {
  const className = 'cm-gutterHover';
  const gutterDOM = document.querySelector('.cm-foldGutter') as HTMLElement | null;

  if (hovered && !globalState.hasModalSheet) {
    gutterDOM?.classList.add(className);
  } else {
    gutterDOM?.classList.remove(className);
  }

  globalState.gutterHovered = hovered;
  adjustGutterPositions('gutterHover');
}

export function applyReducedMotion(reduceMotion: boolean, types: 'both' | 'cursor' | 'gutter' = 'both') {
  if (types === 'both' || types === 'cursor') {
    const cursorLayer = document.querySelector('.cm-cursorLayer') as HTMLElement | null;
    if (cursorLayer !== null) {
      cursorLayer.style.animationTimingFunction = reduceMotion ? 'steps(1)' : '';
    }
  }

  if (types === 'both' || types === 'gutter') {
    const foldGutter = document.querySelector('.cm-foldGutter') as HTMLElement | null;
    if (foldGutter !== null) {
      // Fade with color (not opacity) to avoid compositing the gutter, see #1581.
      foldGutter.style.transition = reduceMotion ? 'color 0s' : 'color 0.4s';
      foldGutter.style.transitionDelay = reduceMotion ? '0s' : '0.1s';
    }
  }
}

function setEditorColors(colors: EditorColors) {
  if (styleSheets.accentColor === undefined) {
    styleSheets.accentColor = createStyleSheet(`
      .cm-md-header:not(.cm-md-quote) {
        color: var(--markedit-markdown-heading-color);
        text-shadow: var(--markedit-markdown-heading-text-shadow);
      }
    `);
  }

  const cssColor = shadowableTextColor(colors.accent);
  updateStyleSheet(styleSheets.accentColor, style => {
    for (const [property, color] of Object.entries(cssColor)) {
      const variable = `--markedit-markdown-heading-${property}`;
      document.documentElement.style.setProperty(variable, color);

      // MarkEdit-theming may remove the heading color declaration.
      // Restore altered bindings on theme updates; changing variables alone cannot restore them.
      const value = `var(${variable})`;
      if (style.getPropertyValue(property) !== value || style.getPropertyPriority(property) !== '') {
        style.setProperty(property, value);
      }
    }
  });

  globalState.colors = colors;
  window.dispatchEvent(new Event('editor-colors-changed'));
}

function enableGutterHoverEffects() {
  const gutterDOM = tryGetGutters();
  if (gutterDOM === null) {
    return;
  }

  if (storage.mouseLeaveHandler !== undefined) {
    gutterDOM.removeEventListener('mouseleave', storage.mouseLeaveHandler);
  }

  if (storage.mouseEnterHandler !== undefined) {
    gutterDOM.removeEventListener('mouseenter', storage.mouseEnterHandler);
    gutterDOM.removeEventListener('mousemove', storage.mouseEnterHandler);
  }

  // Instead of using the :hover pseudo class,
  // which is not reliable on WebKit when releasing the mouse outside the window,
  // we handle hover state manually and expose methods to native. Mouse movement
  // also recovers a missed mouseenter when entering at the window edge.
  storage.mouseLeaveHandler = () => setGutterHovered(false);
  storage.mouseEnterHandler = event => {
    // Use current buttons: mouseup may have happened outside the window
    if (event.buttons === 0 && !globalState.hasModalSheet && !globalState.gutterHovered) {
      setGutterHovered(true);
    }
  };

  setGutterHovered(false);
  gutterDOM.addEventListener('mouseleave', storage.mouseLeaveHandler);
  gutterDOM.addEventListener('mouseenter', storage.mouseEnterHandler);
  gutterDOM.addEventListener('mousemove', storage.mouseEnterHandler);

  // Apply the current reduced-motion settings so gutter transition styles
  // match the active preference.
  applyReducedMotion(isMotionReduced(), 'gutter');
}

function enableGuttersObserver() {
  const gutters = tryGetGutters();
  if (gutters === null) {
    return;
  }

  observeGuttersWidth(gutters);
}

function updateFocusModeStyle(enabled: boolean) {
  if (styleSheets.focusMode === undefined) {
    styleSheets.focusMode = createStyleSheet(`
      .cm-line:not(.cm-selectedLineRange), .cm-gutterElement:not(.cm-activeLineGutter) {
        opacity: 0.25;
      }
    `, false);

    // The state is not initially correct without a focus refresh
    if (enabled) {
      afterDomUpdate(refreshEditFocus);
    }
  }

  styleSheets.focusMode.disabled = !enabled;
}

function setOverscrollBehavior(enabled: boolean) {
  const behavior = enabled ? 'none' : '';
  document.documentElement.style.overscrollBehaviorX = behavior;
  document.body.style.overscrollBehaviorX = behavior;
}

function createStyleSheet(styleText: string, enabled = true) {
  const style = document.createElement('style');
  document.head.appendChild(style);

  style.textContent = styleText;
  style.disabled = !enabled;

  return style;
}

function tryGetGutters() {
  return document.querySelector('.cm-gutters') as HTMLElement | null;
}

const storage: {
  mouseLeaveHandler: (() => void) | undefined;
  mouseEnterHandler: ((event: MouseEvent) => void) | undefined;
} = {
  mouseLeaveHandler: undefined,
  mouseEnterHandler: undefined,
};
