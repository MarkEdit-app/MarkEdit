export * from '@codemirror/commands';

// Explicit exports override the upstream history commands before tree shaking
export {
  history, historyField, historyKeymap, isolateHistory, invertedEffects,
  undo, redo, undoDepth, redoDepth, undoSelection, redoSelection, canUndoSelection, canRedoSelection,
} from '../@vendor/commands/history';
