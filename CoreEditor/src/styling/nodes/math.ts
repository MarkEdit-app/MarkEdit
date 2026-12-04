import { Decoration } from '@codemirror/view';
import { createWidgetDeco } from '../matchers/lezer';
import { createDecoPlugin } from '../helper';
import { PreviewWidget } from '../views';
import { cancelDefaultEvent, showPreview } from '../../modules/preview';
import { blockMathContentTagName } from '../../modules/math';

/**
 * Enable [preview] button for https://katex.org/.
 */
export const previewMath = createDecoPlugin(() => {
  if (!window.config.showPreviewButton) {
    return Decoration.none;
  }

  return createWidgetDeco('BlockMath', node => {
    const state = window.editor.state;
    const code = node.node.getChildren(blockMathContentTagName)
      .map(content => state.sliceDoc(content.from, content.to)).join('');
    if (code.trim().length === 0) {
      return null;
    }

    return new PreviewWidget(node.from + 2);
  });
}, {
  click: showPreview,
  mousedown: cancelDefaultEvent,
});
