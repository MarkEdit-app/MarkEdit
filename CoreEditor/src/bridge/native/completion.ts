import { NativeModule } from '../nativeModule';
import { WebRect } from '../../@types/WebRect';

export interface CompletionAnchor {
  lineText: string;
  prefix: string;
  lineOffset: CodeGen_Int;
  replacementFrom: CodeGen_Int;
  rect: WebRect;
}

/**
 * @shouldExport true
 * @invokePath completion
 * @bridgeName NativeBridgeCompletion
 */
export interface NativeModuleCompletion extends NativeModule {
  requestCompletions(args: { anchor: CompletionAnchor; words: string[]; userInitiated: boolean }): void;
  commitCompletion({ insert }: { insert?: string }): void;
  cancelCompletion(): void;
  selectPrevious(): void;
  selectNext(): void;
  selectTop(): void;
  selectBottom(): void;
}
