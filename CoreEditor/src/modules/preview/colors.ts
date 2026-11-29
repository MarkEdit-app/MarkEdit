import { globalState } from '../../common/store';
import { tryGetEditor } from '../../common/utils';

export function previewColors() {
  const colors = globalState.colors;
  if (colors === undefined) {
    return undefined;
  }

  const editor = tryGetEditor();
  if (editor === null) {
    return { background: colors.background, text: colors.text };
  }

  const style = getComputedStyle(editor.dom);
  const customBackground = style.getPropertyValue('--markedit-editor-background-color').trim() !== '';
  const customText = style.getPropertyValue('--markedit-editor-color').trim() !== '';
  return {
    background: customBackground ? style.backgroundColor : colors.background,
    text: customText ? getComputedStyle(editor.contentDOM).color : colors.text,
    ...(customBackground || customText ? { custom: true } : {}),
  };
}

export function observePreviewColors(update: () => void) {
  const appearance = matchMedia('(prefers-color-scheme: dark)');
  window.addEventListener('editor-colors-changed', update);
  appearance.addEventListener('change', update);

  return {
    stopObserving() {
      window.removeEventListener('editor-colors-changed', update);
      appearance.removeEventListener('change', update);
    },
  };
}
