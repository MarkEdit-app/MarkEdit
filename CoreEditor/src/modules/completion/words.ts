import { Line, Text } from '@codemirror/state';
import { sleep } from '../../common/utils';
import { wordSegmenter } from '../tokenizer';

interface WordIndex {
  prefix: string;
  words: Map<string, string>;
}

const SLICE_BUDGET = 8;
let cache: WeakMap<Text, WordIndex> | undefined;
let collator: Intl.Collator | undefined;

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

export async function documentWords(doc: Text, prefix: string, cancelled?: () => boolean) {
  cache ??= new WeakMap();
  collator ??= new Intl.Collator('en', { usage: 'search', sensitivity: 'accent' });

  const matches = new Map<string, string>();
  const query = prefix.normalize();
  const folded = matchKey(query);
  let deadline = performance.now() + SLICE_BUDGET;

  for (const block of wordBlocks(doc)) {
    // Let pending input interrupt large lookups between blocks
    if (performance.now() >= deadline) {
      await sleep(0);
      if (cancelled?.() === true) {
        return [];
      }

      deadline = performance.now() + SLICE_BUDGET;
    }

    // A longer prefix can reuse both matches and misses from the previous lookup
    let index = cache.get(block);
    if (index === undefined || !folded.startsWith(index.prefix)) {
      index = indexWords(block.toString(), folded);
      cache.set(block, index);
    }

    for (const [word, key] of index.words) {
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

/**
 * Yields blocks of complete lines in document order.
 */
function* wordBlocks(doc: Text): Generator<Text> {
  if (doc.children === null) {
    // CodeMirror reuses unchanged leaves across edits, so they make stable cache keys
    yield doc;
    return;
  }

  for (const child of doc.children) {
    yield* wordBlocks(child);
  }
}

function indexWords(text: string, prefix: string): WordIndex {
  const words = new Map<string, string>();
  if (!matchKey(text.normalize()).includes(prefix)) {
    return { prefix, words };
  }

  // Simple ASCII words need no linguistic segmentation,
  // keep contractions and numbers intact.
  if (!/[\u0080-\uffff]|[':]|\d[.,;]\d/.test(text)) {
    for (const word of text.match(/[a-zA-Z0-9]+/g) ?? []) {
      if (!words.has(word)) {
        words.set(word, word.toUpperCase());
      }
    }

    return { prefix: '', words };
  }

  // Only segment distinct text runs that could contain the prefix
  const runs = new Set(text.split(/[ \t\r\n_。！？、]+/u));
  const candidates = [...runs].filter(run => matchKey(run.normalize()).includes(prefix));
  for (const word of segments(candidates.join(' '))) {
    if (isWord(word) && !words.has(word.segment)) {
      words.set(word.segment, matchKey(word.segment.normalize()));
    }
  }

  return { prefix, words };
}

function matchKey(text: string) {
  // Lowercase first so both ß and ẞ expand to SS.
  return text.toLowerCase().toUpperCase();
}

function segments(text: string) {
  // Match the native completion boundaries in file names and identifiers,
  // but keep decimals.
  if (!text.includes('_') && !text.includes('.')) {
    return wordSegmenter.segment(text);
  }

  return wordSegmenter.segment(text.replace(/_|(?<!\p{N})\.|\.(?!\p{N})/gu, ' '));
}

function isWord(segment: Intl.SegmentData) {
  return segment.isWordLike === true || /[\p{Extended_Pictographic}\p{Regional_Indicator}]/u.test(segment.segment);
}
