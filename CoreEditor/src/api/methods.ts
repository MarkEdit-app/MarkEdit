import { EditorView } from '@codemirror/view';
import { Extension } from '@codemirror/state';
import { LanguageDescription, LanguageSupport } from '@codemirror/language';
import { MarkdownConfig } from '@lezer/markdown';
import { EditorConfigChange, MarkEdit, RuntimeInfo, WorkspaceInfo } from 'markedit-api';
import { markdownConfigurations } from '../extensions';
import { flushPendingUpdate } from '../modules/input';
import { playSystemBeep as beep } from '../common/utils';

type EditorReadyListener = (editor: EditorView) => void;
type EditorConfigChangeListener = (...change: EditorConfigChange) => void;
type HTMLConfig = { matchClosingTags?: boolean };
type HTMLLanguage = (config?: HTMLConfig) => LanguageSupport;

export function onAppReady(listener: () => void) {
  storage.appReadyListeners.push(listener);
}

export function onEditorReady(listener: EditorReadyListener) {
  storage.editorReadyListeners.push(listener);

  if (isEditorReady()) {
    notifyEditorReadySafely(listener, window.editor);
  }
}

export function onEditorConfigChange(listener: EditorConfigChangeListener) {
  storage.editorConfigChangeListeners.push(listener);
}

export function notifyAppReady() {
  storage.appReadyListeners.forEach(listener => listener());
  storage.appReadyListeners = [];
}

export async function openDocument(path: string, options?: Parameters<MarkEdit['openDocument']>[1]): Promise<boolean> {
  flushPendingUpdate();
  return window.nativeModules.api.openDocument({ path, target: options?.target });
}

export async function saveDocument(): Promise<boolean> {
  flushPendingUpdate();
  return window.nativeModules.api.saveDocument();
}

export async function closeDocument(): Promise<boolean> {
  flushPendingUpdate();
  return window.nativeModules.api.closeDocument();
}

export async function recentDocumentPaths(): Promise<string[]> {
  return window.nativeModules.api.recentDocumentPaths();
}

export async function getWorkspaceInfo(): Promise<WorkspaceInfo | undefined> {
  return window.nativeModules.api.getWorkspaceInfo();
}

export function runtimeInfo(): RuntimeInfo {
  const runtimeInfo = window.config.runtimeInfo;
  if (runtimeInfo === undefined) {
    throw new Error('MarkEdit.runtimeInfo() is not implemented in this context.');
  }

  return runtimeInfo;
}

export function terminateApp(): void {
  window.nativeModules.api.terminateApp();
}

export function relaunchApp(): void {
  window.nativeModules.api.relaunchApp();
}

export function playSystemBeep(): void {
  beep();
}

export function addExtension(extension: Extension) {
  storage.extensions.push(extension);

  if (isEditorReady()) {
    window.editor.dispatch({
      effects: window.dynamics.extensionConfigurator?.reconfigure(userExtensions()),
    });
  }
}

export function addMarkdownConfig(config: MarkdownConfig | MarkdownConfig[]) {
  if (Array.isArray(config)) {
    storage.markdownConfigs.push(...config);
  } else {
    storage.markdownConfigs.push(config);
  }

  reconfigureMarkdown();
}

export function addCodeLanguage(language: LanguageDescription | LanguageDescription[]) {
  if (Array.isArray(language)) {
    storage.codeLanguages.push(...language);
  } else {
    storage.codeLanguages.push(language);
  }

  reconfigureMarkdown();
}

export function overrideHTMLLanguage(html: HTMLLanguage) {
  storage.htmlLanguage = html;
  reconfigureMarkdown();
}

export function notifyEditorReady(editorView: EditorView) {
  const listeners = storage.editorReadyListeners;
  listeners.forEach(listener => notifyEditorReadySafely(listener, editorView));
}

export function notifyEditorConfigChange(...change: EditorConfigChange) {
  storage.editorConfigChangeListeners.forEach(listener => {
    try {
      listener(...change);
    } catch (error) {
      console.error('Failed to notify an editor-config-change listener:', error);
    }
  });
}

export function userExtensions(): Extension[] {
  return storage.extensions;
}

export function userMarkdownConfigs(): MarkdownConfig[] {
  return storage.markdownConfigs;
}

export function userCodeLanguages(): LanguageDescription[] {
  return storage.codeLanguages;
}

export function userHTMLLanguage(): HTMLLanguage | undefined {
  return storage.htmlLanguage;
}

function reconfigureMarkdown() {
  if (isEditorReady()) {
    window.editor.dispatch({
      effects: window.dynamics.markdownConfigurator?.reconfigure(markdownConfigurations()),
    });
  }
}

function isEditorReady() {
  return typeof window.editor.dispatch === 'function';
}

function notifyEditorReadySafely(listener: EditorReadyListener, editorView: EditorView) {
  try {
    listener(editorView);
  } catch (error) {
    console.error('Failed to notify an editor-ready listener:', error);
  }
}

const storage: {
  appReadyListeners: (() => void)[];
  editorReadyListeners: EditorReadyListener[];
  editorConfigChangeListeners: EditorConfigChangeListener[];
  extensions: Extension[];
  markdownConfigs: MarkdownConfig[];
  codeLanguages: LanguageDescription[];
  htmlLanguage?: HTMLLanguage;
} = {
  appReadyListeners: [],
  editorReadyListeners: [],
  editorConfigChangeListeners: [],
  extensions: [],
  markdownConfigs: [],
  codeLanguages: [],
  htmlLanguage: undefined,
};
