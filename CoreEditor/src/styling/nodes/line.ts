import { BlockInfo, layer, RectangleMarker } from '@codemirror/view';
import { EditorSelection } from '@codemirror/state';
import { getLayerOrigin } from '../helper';
import { almostEqual, getViewportScale } from '../../common/utils';
import { getLineElement } from '../../modules/lines';

const rectPadding = 2.0;
const layerClass = 'cm-md-activeIndicator';

/**
 * Line level indentations make the background of active lines partially drawn,
 * use this home-made version to have full-width indicators.
 *
 * It just finds all active lines and creates wider layers to "replace" them.
 */
export const lineIndicatorLayer = layer({
  class: 'cm-md-activeLine',
  above: false,
  markers: editor => {
    if (window.config.readOnlyMode) {
      return [];
    }

    const contentRect = editor.contentDOM.getBoundingClientRect();
    const origin = getLayerOrigin(editor);
    const lineBlocks: BlockInfo[] = [];
    const ranges = editor.state.selection.ranges;

    // Find out all lines, skip overlapping ranges
    let lastBlockPos = -1;
    for (const range of ranges) {
      const lineBlock = editor.lineBlockAt(range.head);
      if (lineBlock.from > lastBlockPos) {
        lineBlocks.push(lineBlock);
        lastBlockPos = lineBlock.from;
      }
    }

    return lineBlocks.map(lineBlock => new Layer(contentRect, origin, lineBlock));
  },
  update: update => update.selectionSet ||
    update.docChanged ||
    update.viewportChanged ||
    update.geometryChanged ||
    update.transactions.some(transaction => transaction.reconfigured),
});

class Layer extends RectangleMarker {
  // Used for object equality
  private readonly rect: DOMRect;

  constructor(contentRect: DOMRect, origin: { left: number; top: number }, lineBlock: BlockInfo) {
    const lineRect = getLineElement(lineBlock.from)?.getBoundingClientRect();

    // The rect is wider than lineRect, it fills the entire contentDOM
    const rectToDraw = (() => {
      const scale = getViewportScale();
      const width = contentRect.width * scale;
      const left = contentRect.left - origin.left;

      // Rely on the actual line element for precise calculation
      if (lineRect !== undefined) {
        return new DOMRect(left, lineRect.top - origin.top, width, lineRect.height);
      }

      // Only reached when the line isn't rendered, forRange hit-tests the DOM and is expensive
      const range = EditorSelection.range(lineBlock.from, lineBlock.to);
      const rects = RectangleMarker.forRange(window.editor, 'cm-md-rectMerger', range);
      if (rects.length === 0) {
        // Invalid RectangleMarker length, might be scrolling
        return new DOMRect(0, 0, 0, 0);
      }

      // The rect that is slightly taller than the caret, centered vertically
      const top = rects.reduce((acc, cur) => Math.min(acc, cur.top), 1e9);
      const height = rects.reduce((acc, cur) => Math.max(acc, cur.top + cur.height), -1e9) - top;
      return new DOMRect(left, top - rectPadding, width, height + rectPadding * 2);
    })();

    super(layerClass, rectToDraw.left, rectToDraw.top, rectToDraw.width, rectToDraw.height);
    this.rect = rectToDraw;
  }

  eq(other: Layer): boolean {
    return almostEqual(this.rect.x, other.rect.x) &&
    almostEqual(this.rect.y, other.rect.y) &&
    almostEqual(this.rect.width, other.rect.width) &&
    almostEqual(this.rect.height, other.rect.height);
  }
}
