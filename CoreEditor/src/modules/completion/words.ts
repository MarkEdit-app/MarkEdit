import { Line, Text } from '@codemirror/state';
import { EditorView } from '@codemirror/view';
import { wordSegmenter } from '../tokenizer';

interface WordIndex {
  doc: Text;
  words: Map<string, string>;
}

const cache = new WeakMap<EditorView, { before: WordIndex; after: WordIndex }>();
const collator = new Intl.Collator(
  'en', // Keep prefix matching independent of the user's locale
  { usage: 'search', sensitivity: 'accent' },
);

export function completionWord(line: Line, pos: number) {
  const column = pos - line.from;
  if (line.text[column - 1] === ' ') {
    // After a space, NSSpellChecker needs an empty range at the space, but insertion is after it
    return { prefix: '', lineOffset: column - 1, replacementFrom: pos };
  }

  const word = segments(line.text).containing(Math.max(0, column - 1));
  if (word === undefined || !isWord(word)) {
    return undefined;
  }

  return { prefix: word.segment, lineOffset: word.index, replacementFrom: line.from + word.index };
}

export function documentWords(editor: EditorView, line: Line, prefix: string) {
  // While typing, only the current line usually changes,
  // Text.eq skips shared subtrees.
  const doc = editor.state.doc;
  const previous = cache.get(editor);
  const before = indexWords(doc.slice(0, line.from), previous?.before);
  const after = indexWords(doc.slice(line.to), previous?.after);
  cache.set(editor, { before, after });

  const matches = new Map<string, string>();
  const query = prefix.normalize();
  const folded = matchKey(query);

  for (const { words } of [before, indexWords(doc.slice(line.from, line.to)), after]) {
    for (const [word, key] of words) {
      if (!key.startsWith(folded)) {
        continue;
      }

      // Verify the original prefix: uppercasing "ß" would otherwise make it match "s"
      const spelling = word.normalize();
      if (spelling === query || matches.has(spelling) || collator.compare(spelling.slice(0, query.length), query) !== 0) {
        continue;
      }

      matches.set(spelling, word);
      if (matches.size === 25) {
        // The native panel displays at most 25 candidates
        return [...matches.values()];
      }
    }
  }

  return [...matches.values()];
}

function indexWords(doc: Text, previous?: WordIndex): WordIndex {
  if (previous !== undefined && doc.eq(previous.doc)) {
    return previous;
  }

  const words = new Map<string, string>();
  for (const word of segments(doc.toString())) {
    if (isWord(word) && !words.has(word.segment)) {
      words.set(word.segment, matchKey(word.segment.normalize()));
    }
  }

  return { doc, words };
}

function matchKey(text: string) {
  // Lowercase first so both ß and ẞ expand to SS.
  return text.toLowerCase().toUpperCase();
}

function segments(text: string) {
  // Match the native completion boundaries in file names and identifiers,
  // but keep decimals.
  return wordSegmenter.segment(text.replace(/_|(?<!\p{N})\.|\.(?!\p{N})/gu, ' '));
}

function isWord(segment: Intl.SegmentData) {
  return segment.isWordLike === true || /[\p{Extended_Pictographic}\p{Regional_Indicator}]/u.test(segment.segment);
}
