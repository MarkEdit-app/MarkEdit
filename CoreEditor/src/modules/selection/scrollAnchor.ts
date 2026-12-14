import { BlockType, EditorView } from '@codemirror/view';

/**
 * Match a visible line, preferably with its neighbors, uniquely in both versions.
 * This deliberately avoids fuzzy matches: unrelated or ambiguous text keeps the
 * old scroll offset instead. Only a few visible lines are searched, not a full diff.
 */
export function findScrollAnchor(view: EditorView, content: string) {
  const scroller = view.scrollDOM;
  if (scroller.scrollTop === 0 || scroller.clientHeight === 0) {
    return undefined;
  }

  const doc = view.state.doc;
  const previous = `\n${doc.toString()}\n`;
  const updated = `\n${content.replace(/\r\n?/g, '\n')}\n`;
  if (previous === updated) {
    return undefined;
  }

  // Flush pending viewport changes before reading cached line blocks
  view.requestMeasure();
  view.lineBlockAtHeight(0);

  const bounds = scroller.getBoundingClientRect();
  const documentTop = view.documentTop;
  const contentLeft = view.contentDOM.getBoundingClientRect().left;
  const blocks = view.viewportLineBlocks.filter(block =>
    block.type === BlockType.Text
    && documentTop + block.bottom > bounds.top
    && documentTop + block.top < bounds.bottom,
  ).slice(0, 8);

  for (const block of blocks) {
    const pos = view.posAtCoords({
      x: Math.max(bounds.left, contentLeft) + 1,
      y: Math.max(bounds.top, documentTop + block.top) + 1,
    });

    if (pos === null || pos < block.from || pos > block.to) {
      continue;
    }

    const coords = view.coordsAtPos(pos);
    if (coords === null) {
      continue;
    }

    const line = doc.lineAt(pos);
    if (!/[\p{L}\p{N}]/u.test(line.text) || !updated.includes(`\n${line.text}\n`)) {
      continue;
    }

    const before = doc.line(Math.max(1, line.number - 1));
    const after = doc.line(Math.min(doc.lines, line.number + 1));

    for (const [from, to] of [
      [before.from, after.to],
      [line.from, after.to],
      [before.from, line.to],
      [line.from, line.to],
    ]) {
      const text = doc.sliceString(from, to);
      if (text.trim().length < 16) {
        continue;
      }

      const needle = `\n${text}\n`;
      const match = updated.indexOf(needle);
      if (match === -1 || updated.indexOf(needle, match + 1) !== -1) {
        continue;
      }

      if (previous.indexOf(needle) === from && previous.indexOf(needle, from + 1) === -1) {
        return {
          pos: match + pos - from,
          offset: (coords.top - bounds.top) / view.scaleY,
        };
      }
    }
  }

  return undefined;
}
