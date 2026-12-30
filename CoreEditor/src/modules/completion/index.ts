import { EditorView, keymap } from '@codemirror/view';
import { EditorSelection, EditorState, Prec } from '@codemirror/state';
import { syntaxTree } from '@codemirror/language';
import { startCompletion as startTooltipCompletion, closeCompletion as closeTooltipCompletion, completionStatus as tooltipCompletionStatus, CompletionContext, CompletionResult, insertCompletionText, pickedCompletion, Completion, autocompletion, completionKeymap } from '@codemirror/autocomplete';
import { isComposing } from '../../common/store';
import { getRect } from '../selection';
import { completionWord, documentWords } from './words';
import { getFootnoteLabels, getReferenceLinkLabels } from '../link';
import { getLinkAnchor, getTableOfContents } from '../toc';
import { getFileInfo, listFiles } from '../../api/files';

export const autocompleteExtensions = [
  autocompletion({
    icons: false,
    defaultKeymap: false, // See the filtered completionKeymap below
    activateOnTypingDelay: 200,
    compareCompletions: () => 0, // Don't sort options
  }),

  Prec.highest(keymap.of(completionKeymap
    // In some keyboards this is used to insert the backtick, see #1171
    .filter(binding => binding.mac !== 'Alt-`')
    .map(binding => ['ArrowDown', 'ArrowUp', 'PageDown', 'PageUp'].includes(binding.key ?? '') ? {
      ...binding,
      run: editor => {
        const handled = binding.run?.(editor) ?? false;
        if (handled) {
          requestAnimationFrame(ensureVisibleRect);
        }

        return handled;
      },
    } : binding))),
];

// https://codemirror.net/docs/ref/#state.EditorState.languageDataAt
export const standardLinkCompletion = {
  autocomplete: async(context: CompletionContext): Promise<CompletionResult | null> => {
    const match = context.matchBefore(/[#./^].*/);
    if (match === null) {
      return null;
    }

    const nodeName = linkNodeName(context.state, context.pos);
    const insideLink = nodeName !== undefined;
    const hasPartialLink = context.matchBefore(/\[.*\]\([^)]*/) !== null;
    if (!insideLink && !hasPartialLink) {
      return null;
    }

    const matchText = match.text;
    const partialMode = !insideLink && hasPartialLink;
    const boundaryPos = partialMode ? undefined : bracketBoundary(context);
    const closeBracket = partialMode ? ')' : '';

    const applyCompletion = (editor: EditorView, completion: Completion, from: number, to: number, text: string) => {
      editor.dispatch({
        ...insertCompletionText(editor.state, text, from, to),
        annotations: pickedCompletion.of(completion),
      });

      if (closeBracket.length > 0) {
        editor.dispatch({
          selection: EditorSelection.cursor(from + text.length - closeBracket.length),
        });
      }
    };

    // Internal anchors like [title](#heading)
    if (matchText.startsWith('#') && nodeName !== 'Image') {
      return {
        from: match.from,
        to: boundaryPos,
        options: getTableOfContents().map(info => {
          const label = '#' + getLinkAnchor(info.title);
          return {
            type: 'text',
            label,
            apply: (editor, completion, from, to) => applyCompletion(editor, completion, from, to, label + closeBracket),
          };
        }),
        validFor: /^#[\p{L}\p{N}_]*$/u,
      };
    }

    // Relative file paths like [file](/docs.md)
    if (matchText.startsWith('.') || matchText.startsWith('/')) {
      const directory = matchText.includes('/') ? matchText.substring(0, matchText.lastIndexOf('/')) : matchText;
      const parentPath = (await getFileInfo())?.parentPath ?? '';
      const filenames = (await listFiles(joinPaths(parentPath, directory)))?.filter(name => name !== '.DS_Store');

      return {
        from: match.from,
        to: boundaryPos,
        options: (filenames ?? []).map(filename => {
          const label = joinPaths(directory, filename);
          return {
            type: 'text',
            label,
            apply: async(editor, completion, from, to) => {
              const filePath = joinPaths(parentPath, label);
              const isDirectory = (await getFileInfo(filePath))?.isDirectory === true;
              const escapedText = label.replace(/ /g, '%20');
              const textToApply = (isDirectory ? joinPaths(escapedText, '') : escapedText) + closeBracket;
              applyCompletion(editor, completion, from, to, textToApply);

              if (isDirectory) {
                setTimeout(() => startTooltipCompletion(editor), 200);
              }
            },
          };
        }),
      };
    }

    // Footnotes like [^footnote]
    if (matchText.startsWith('^')) {
      return {
        from: match.from,
        options: getFootnoteLabels(context.state).map(label => ({ type: 'text', label })),
      };
    }

    return null;
  },
};

// https://codemirror.net/docs/ref/#state.EditorState.languageDataAt
export const referenceLinkCompletion = {
  autocomplete: (context: CompletionContext): CompletionResult | null => {
    const regex = /(\[.+\]\[).*/;
    const match = context.matchBefore(regex);
    if (match === null || context.tokenBefore(['Link']) === null) {
      return null;
    }

    const prefix = match.text.match(regex);
    const offset = prefix === null ? 0 : prefix[1].length;
    return {
      from: match.from + offset,
      to: bracketBoundary(context),
      options: getReferenceLinkLabels(context.state).map(label => ({ type: 'text', label })),
    };
  },
};

/**
 * Send the word, its position and document matches together.
 *
 * The native panel adds system suggestions and sends the chosen replacement back to CoreEditor.
 */
export function startCompletion({ afterDelay, userInitiated } = { afterDelay: 0, userInitiated: true }) {
  cancelPendingCompletion();

  // Wait for the typing pause before doing any document work
  const editor = window.editor;
  const timer = setTimeout(async () => {
    if (window.editor !== editor || isComposing() || (!userInitiated && !window.config.suggestWhileTyping && !isPanelVisible())) {
      return;
    }

    const state = editor.state;
    const pos = state.selection.main.to;
    if (linkNodeName(state, pos) !== undefined) {
      return toggleTooltipCompletion();
    }

    const line = state.doc.lineAt(pos);
    const word = completionWord(line, pos);
    if (word === undefined) {
      return window.nativeModules.completion.cancelCompletion();
    }

    let words: string[] = [];
    if (window.config.completeFromDocument && word.prefix.length > 0) {
      const cancelled = () => storage.cancellable !== timer
        || window.editor !== editor
        || editor.state.doc !== state.doc
        || !editor.state.selection.eq(state.selection)
        || isComposing();

      words = await documentWords(
        state.doc,
        word.prefix,
        cancelled,
      );

      if (cancelled()) {
        return;
      }
    }

    const rect = getRect(word.replacementFrom);
    if (rect === undefined) {
      return window.nativeModules.completion.cancelCompletion();
    }

    window.nativeModules.completion.requestCompletions({
      anchor: {
        lineText: line.text,
        prefix: word.prefix,
        lineOffset: word.lineOffset as CodeGen_Int,
        replacementFrom: word.replacementFrom as CodeGen_Int,
        rect,
      },
      words: window.config.completeFromDocument ? words : [],
      userInitiated,
    });
  }, afterDelay);

  storage.cancellable = timer;
}

export function cancelPendingCompletion() {
  if (storage.cancellable !== undefined) {
    clearTimeout(storage.cancellable);
    storage.cancellable = undefined;
  }
}

export function setPanelVisible(visible: boolean) {
  if (!visible) {
    cancelPendingCompletion();
  }

  storage.panelVisible = visible;
}

export function isPanelVisible() {
  return storage.panelVisible;
}

export function hasTooltipCompletion() {
  return tooltipCompletionStatus(window.editor.state) === 'active';
}

export function acceptInlinePrediction(prediction: string) {
  const editor = window.editor;
  const anchor = editor.state.selection.main.to;
  const line = editor.state.doc.lineAt(anchor);

  // Generate a slice for string comparison.
  //
  // For example, we are typing "Hello, ple" and the prediction is "please",
  // the slice would be "o, ple".
  const slice = editor.state.sliceDoc(Math.max(line.from, anchor - prediction.length), anchor);

  // Figure out the first offset that makes the substring a prefix of the prediction.
  //
  // For the "o, ple" and "please" example, the offset will be 3,
  // so that we are replacing "ple" with "please" to accept the inline prediction.
  for (let offset = 0; offset < slice.length; ++offset) {
    if (prediction.startsWith(slice.substring(offset))) {
      const from = anchor - slice.length + offset;
      return editor.dispatch({
        changes: { from, to: anchor, insert: prediction },
        selection: EditorSelection.cursor(from + prediction.length),
      });
    }
  }
}

function toggleTooltipCompletion() {
  if (hasTooltipCompletion()) {
    closeTooltipCompletion(window.editor);
  } else {
    startTooltipCompletion(window.editor);
  }
}

function linkNodeName(state: EditorState, pos: number) {
  const nodeName = syntaxTree(state).resolveInner(pos).name;
  if (['Link', 'Image', 'URL'].includes(nodeName)) {
    return nodeName;
  }

  return undefined;
}

function joinPaths(path1: string, path2: string) {
  if (path1.endsWith('/')) {
    return path1 + path2;
  }

  return path1 + '/' + path2;
}

function bracketBoundary(context: CompletionContext) {
  let offset = context.state.selection.main.to;
  const lineEnd = context.state.doc.lineAt(offset).to;

  while (offset < lineEnd) {
    const ch = context.state.sliceDoc(offset, offset + 1);
    if (ch === ')' || ch === ']') {
      return offset;
    }

    ++offset;
  }

  return undefined;
}

function ensureVisibleRect() {
  const list = document.querySelector<HTMLElement>('.cm-tooltip-autocomplete ul');
  const selected = list?.querySelector<HTMLElement>('li[aria-selected]') as HTMLElement | null;
  if (list === null || selected === null) {
    return;
  }

  const listRect = list.getBoundingClientRect();
  const selectedRect = selected.getBoundingClientRect();
  const scaleY = list.offsetHeight === 0 ? 0 : listRect.height / list.offsetHeight;
  if (!Number.isFinite(scaleY) || scaleY <= 0) {
    return;
  }

  const style = getComputedStyle(list);
  const paddingTop = parseFloat(style.paddingTop) || 0;
  const paddingBottom = parseFloat(style.paddingBottom) || 0;
  const top = listRect.top + paddingTop * scaleY;
  const bottom = listRect.bottom - paddingBottom * scaleY;

  if (selectedRect.top < top) {
    list.scrollTop -= (top - selectedRect.top) / scaleY;
  } else if (selectedRect.bottom > bottom) {
    list.scrollTop += (selectedRect.bottom - bottom) / scaleY;
  }
}

const storage: {
  cancellable: ReturnType<typeof setTimeout> | undefined;
  panelVisible: boolean;
} = {
  cancellable: undefined,
  panelVisible: false,
};
