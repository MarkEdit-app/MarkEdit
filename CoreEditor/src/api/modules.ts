import * as cmView from '@codemirror/view';
import * as cmState from '@codemirror/state';
import * as cmLanguage from '@codemirror/language';
import * as cmLangMarkdown from '@codemirror/lang-markdown';
import * as cmCommands from './commands';
import * as cmSearch from '@codemirror/search';
import * as cmAutocomplete from '@codemirror/autocomplete';

import * as lezerCommon from '@lezer/common';
import * as lezerHighlight from '@lezer/highlight';
import * as lezerMarkdown from '@lezer/markdown';
import * as lezerLr from '@lezer/lr';

import { TextEditor } from './editor';
import { Translator } from './translation';
import { languageModel } from './languageModel';
import { secretStorage } from './secretStorage';

import { onAppReady, onEditorReady, onEditorConfigChange, openDocument, saveDocument, closeDocument, recentDocumentPaths, getWorkspaceInfo, addExtension, addMarkdownConfig, addCodeLanguage, overrideHTMLLanguage, runtimeInfo, terminateApp, relaunchApp, playSystemBeep } from './methods';
import { addMainMenuItem, addToolbarItem, invalidateToolbarItem, showContextMenu, showAlert, showTextBox, showOpenPanel, showSavePanel, showPrintPanel, runService, openApplication } from './ui';
import { openFile, createFile, deleteFile, moveFile, revealFile, listFiles, getFileContent, getFileObject, getFileInfo, getDirectoryPath } from './files';
import { getFileVersions, getFileVersionContent, restoreFileVersion, deleteLocalFileVersions } from './fileVersion';
import { getPasteboardItems, getPasteboardString } from './pasteboard';

export function initMarkEditModules() {
  const codemirror = {
    view: cmView,
    state: cmState,
    language: cmLanguage,
    langMarkdown: cmLangMarkdown,
    commands: { ...cmCommands },
    search: cmSearch,
    autocomplete: cmAutocomplete,
  };

  const lezer = {
    common: lezerCommon,
    highlight: lezerHighlight,
    markdown: lezerMarkdown,
    lr: lezerLr,
  };

  MarkEdit.editorAPI = new TextEditor();
  MarkEdit.translationService = new Translator();
  MarkEdit.languageModel = languageModel;
  MarkEdit.secretStorage = secretStorage;
  MarkEdit.codemirror = codemirror;
  MarkEdit.lezer = lezer;

  MarkEdit.runtimeInfo = runtimeInfo;
  MarkEdit.terminateApp = terminateApp;
  MarkEdit.relaunchApp = relaunchApp;
  MarkEdit.playSystemBeep = playSystemBeep;
  MarkEdit.onAppReady = onAppReady;
  MarkEdit.onEditorReady = onEditorReady;
  MarkEdit.onEditorConfigChange = onEditorConfigChange;
  MarkEdit.openDocument = openDocument;
  MarkEdit.saveDocument = saveDocument;
  MarkEdit.closeDocument = closeDocument;
  MarkEdit.recentDocumentPaths = recentDocumentPaths;
  MarkEdit.getWorkspaceInfo = getWorkspaceInfo;
  MarkEdit.addExtension = addExtension;
  MarkEdit.addMarkdownConfig = addMarkdownConfig;
  MarkEdit.addCodeLanguage = addCodeLanguage;
  MarkEdit.overrideHTMLLanguage = overrideHTMLLanguage;
  MarkEdit.addMainMenuItem = addMainMenuItem;
  MarkEdit.addToolbarItem = addToolbarItem;
  MarkEdit.invalidateToolbarItem = invalidateToolbarItem;
  MarkEdit.showContextMenu = showContextMenu;
  MarkEdit.showAlert = showAlert;
  MarkEdit.showTextBox = showTextBox;
  MarkEdit.showOpenPanel = showOpenPanel;
  MarkEdit.showSavePanel = showSavePanel;
  MarkEdit.showPrintPanel = showPrintPanel;
  MarkEdit.runService = runService;
  MarkEdit.openApplication = openApplication;
  MarkEdit.openFile = openFile;
  MarkEdit.createFile = createFile;
  MarkEdit.deleteFile = deleteFile;
  MarkEdit.moveFile = moveFile;
  MarkEdit.revealFile = revealFile;
  MarkEdit.listFiles = listFiles;
  MarkEdit.getFileContent = getFileContent;
  MarkEdit.getFileObject = getFileObject;
  MarkEdit.getFileInfo = getFileInfo;
  MarkEdit.getDirectoryPath = getDirectoryPath;
  MarkEdit.getFileVersions = getFileVersions;
  MarkEdit.getFileVersionContent = getFileVersionContent;
  MarkEdit.restoreFileVersion = restoreFileVersion;
  MarkEdit.deleteLocalFileVersions = deleteLocalFileVersions;
  MarkEdit.getPasteboardItems = getPasteboardItems;
  MarkEdit.getPasteboardString = getPasteboardString;

  // Override the share method to provide a clear error message
  navigator.share = (_: ShareData): Promise<void> => {
    return Promise.reject(new Error(
      'Navigator.share() is not allowed in this context. Use MarkEdit.showSavePanel() instead.',
    ));
  };

  const modules = {
    'markedit-api': { MarkEdit },
    '@codemirror/view': codemirror.view,
    '@codemirror/state': codemirror.state,
    '@codemirror/language': codemirror.language,
    '@codemirror/lang-markdown': codemirror.langMarkdown,
    '@codemirror/commands': codemirror.commands,
    '@codemirror/search': codemirror.search,
    '@codemirror/autocomplete': codemirror.autocomplete,
    '@lezer/common': lezer.common,
    '@lezer/highlight': lezer.highlight,
    '@lezer/markdown': lezer.markdown,
    '@lezer/lr': lezer.lr,
  };

  const require = (id: string) => {
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const module = (modules as any)[id];
    if (module !== undefined) {
      return module;
    }

    console.error(`Failed to require module: "${id}", supported modules: ${Object.keys(modules).join(', ')}`);
    return {};
  };

  window.require = require as NodeJS.Require;
}

export function initThemeExtractors() {
  type Extension = cmState.Extension;
  type Theme = Extension & {
    value?: {
      rules?: string[];
      specs?: cmLanguage.TagStyle[];
    };
  };

  function flattenThemes(node: Extension): Extension[] {
    if (Array.isArray(node)) {
      return node.flatMap(flattenThemes);
    } else if ('extension' in node && node.extension !== node) {
      return flattenThemes(node.extension);
    } else {
      return [node];
    }
  }

  // Private methods used in MarkEdit-theming to stably extract theme properties
  window.__extractStyleRules__ = (theme: Theme) => theme.value?.rules;
  window.__extractHighlightSpecs__ = (theme: Theme) => theme.value?.specs;
  window.__flattenThemeExtensions__ = flattenThemes;
}
