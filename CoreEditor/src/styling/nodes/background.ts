import { Direction, EditorView, layer, RectangleMarker } from '@codemirror/view';
import { Prec } from '@codemirror/state';

const blocks = [
  ['cm-md-codeBlockWrapper', 'cm-md-codeBlockBackground'],
  ['cm-md-frontMatterWrapper', 'cm-md-frontMatterBackground'],
  ['cm-md-tableWrapper', 'cm-md-tableBackground'],
] as const;

const selector = blocks.map(([wrapper]) => `.${wrapper}`).join(', ');

/**
 * Paint below selection without changing the wrappers' stacking or positioning.
 */
export const blockBackgroundLayer = [
  EditorView.baseTheme({
    '.cm-md-blockBackgroundLayer': { pointerEvents: 'none' },
  }),
  Prec.lowest(layer({
    class: 'cm-md-blockBackgroundLayer',
    above: false,
    markers: view => {
      const scroller = view.scrollDOM;
      const bounds = scroller.getBoundingClientRect();
      const left = view.textDirection === Direction.LTR ? bounds.left : bounds.right - scroller.clientWidth * view.scaleX;
      const origin = {
        left: left - scroller.scrollLeft * view.scaleX,
        top: bounds.top - scroller.scrollTop * view.scaleY,
      };

      const markers: BackgroundMarker[] = [];
      for (const wrapper of view.contentDOM.querySelectorAll<HTMLElement>(selector)) {
        if (wrapper.closest('.cm-content') !== view.contentDOM) {
          continue;
        }

        const rect = wrapper.getBoundingClientRect();
        if (rect.width === 0 || rect.height === 0) {
          continue;
        }

        for (const [wrapperClass, backgroundClass] of blocks) {
          if (wrapper.classList.contains(wrapperClass)) {
            markers.push(new BackgroundMarker(
              backgroundClass, rect, origin, view.scaleX, view.scaleY, getComputedStyle(wrapper).borderRadius,
            ));
          }
        }
      }

      return markers;
    },
    update: update => update.docChanged ||
      update.viewportChanged ||
      update.geometryChanged ||
      update.transactions.some(transaction => transaction.reconfigured),
  })),
];

class BackgroundMarker extends RectangleMarker {
  constructor(
    className: string,
    rect: DOMRect,
    origin: { left: number; top: number },
    private readonly scaleX: number,
    private readonly scaleY: number,
    private readonly radius: string,
  ) {
    super(
      className,
      rect.left - origin.left,
      rect.top - origin.top,
      rect.width / scaleX,
      rect.height / scaleY,
    );
  }

  eq(other: BackgroundMarker) {
    return super.eq(other) &&
      this.scaleX === other.scaleX &&
      this.scaleY === other.scaleY &&
      this.radius === other.radius;
  }

  draw() {
    const dom = super.draw();
    this.style(dom);
    return dom;
  }

  update(dom: HTMLDivElement, previous: RectangleMarker) {
    if (!super.update(dom, previous)) {
      return false;
    }

    this.style(dom);
    return true;
  }

  private style(dom: HTMLDivElement) {
    dom.style.borderRadius = this.radius;
    dom.style.transformOrigin = 'top left';
    dom.style.transform = `scale(${this.scaleX}, ${this.scaleY})`;
  }
}
