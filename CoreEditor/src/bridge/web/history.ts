import { WebModule } from '../webModule';
import { UndoRedoState, undo, redo, getUndoRedoState, markContentClean } from '../../modules/history';

/**
 * @shouldExport true
 * @invokePath history
 * @overrideModuleName WebBridgeHistory
 */
export interface WebModuleHistory extends WebModule {
  undo(): void;
  redo(): void;
  getUndoRedoState(): UndoRedoState;
  markContentClean(): void;
}

export class WebModuleHistoryImpl implements WebModuleHistory {
  undo(): void {
    undo();
  }

  redo(): void {
    redo();
  }

  getUndoRedoState(): UndoRedoState {
    return getUndoRedoState();
  }

  markContentClean(): void {
    markContentClean();
  }
}
