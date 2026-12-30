import { WebModule } from '../webModule';
import { selectWholeDocument, selectedMainText, scrollToSelection, gotoLine, refreshEditFocus } from '../../modules/selection';
import { navigateGoBack } from '../../modules/selection/navigate';

/**
 * @shouldExport true
 * @invokePath selection
 * @overrideModuleName WebBridgeSelection
 */
export interface WebModuleSelection extends WebModule {
  selectWholeDocument(): void;
  getText(): string;
  scrollToSelection(): void;
  gotoLine({ lineNumber }: { lineNumber: CodeGen_Int }): void;
  refreshEditFocus(): void;
  navigateGoBack(): void;
}

export class WebModuleSelectionImpl implements WebModuleSelection {
  selectWholeDocument(): void {
    selectWholeDocument();
  }

  getText(): string {
    return selectedMainText();
  }

  scrollToSelection(): void {
    scrollToSelection();
  }

  gotoLine({ lineNumber }: { lineNumber: CodeGen_Int }): void {
    gotoLine(lineNumber);
  }

  refreshEditFocus(): void {
    refreshEditFocus();
  }

  navigateGoBack(): void {
    navigateGoBack();
  }
}
