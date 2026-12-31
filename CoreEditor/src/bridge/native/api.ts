import { CreateFileOptions, MoveFileOptions, OpenPanelOptions, PrintPanelOptions, SavePanelOptions } from 'markedit-api';
import { NativeModule } from '../nativeModule';
import { WebMenuItem } from '../../@types/WebMenuItem';
import { WebPoint } from '../../@types/WebPoint';
import { WebToolbarItem } from '../../@types/WebToolbarItem';

/**
 * @shouldExport true
 * @invokePath api
 * @bridgeName NativeBridgeAPI
 */
export interface NativeModuleAPI extends NativeModule {
  openDocument(args: { path: string; target?: 'automatic' | 'window' | 'tab' }): Promise<boolean>;
  saveDocument(): Promise<boolean>;
  closeDocument(): Promise<boolean>;
  recentDocumentPaths(): Promise<string[]>;
  getWorkspaceInfo(): Promise<CodeGen_Dict | undefined>;
  addMainMenuItems({ items }: { items: WebMenuItem[] }): void;
  addToolbarItems({ items }: { items: WebToolbarItem[] }): void;
  invalidateToolbarItem({ id }: { id: string }): void;
  showContextMenu(args: { items: WebMenuItem[]; location: WebPoint; highlightedIndex?: CodeGen_Int }): void;
  showAlert(args: { title?: string; message?: string; buttons?: string[] }): Promise<CodeGen_Int>;
  showTextBox(args: { title?: string; placeholder?: string; defaultValue?: string }): Promise<string | undefined>;
  showOpenPanel({ options }: { options: OpenPanelOptions }): Promise<string[] | undefined>;
  showSavePanel({ options }: { options: SavePanelOptions }): Promise<boolean>;
  showPrintPanel({ options }: { options: PrintPanelOptions }): Promise<boolean>;
  runService({ name, input }: { name: string; input?: string }): Promise<boolean>;
  openApplication({ bundleIdentifier }: { bundleIdentifier: string }): Promise<boolean>;
  openFile({ path }: { path: string }): Promise<boolean>;
  createFile({ options }: { options: CreateFileOptions }): Promise<boolean>;
  deleteFile({ path }: { path: string }): Promise<boolean>;
  moveFile({ options }: { options: MoveFileOptions }): Promise<boolean>;
  revealFile({ path }: { path: string | undefined }): Promise<boolean>;
  listFiles({ path }: { path: string }): Promise<string[] | undefined>;
  getFileContent({ path }: { path: string | undefined }): Promise<string | undefined>;
  getFileObject({ path }: { path: string | undefined }): Promise<string | undefined>;
  getFileInfo({ path }: { path: string | undefined }): Promise<string | undefined>;
  getFileVersions(): Promise<string | undefined>;
  getFileVersionContent({ id }: { id: string }): Promise<string | undefined>;
  restoreFileVersion({ id }: { id: string }): Promise<boolean>;
  deleteLocalFileVersions({ ids }: { ids: string[] }): Promise<boolean>;
  getPasteboardItems(): Promise<string | undefined>;
  getPasteboardString(): Promise<string | undefined>;
  terminateApp(): void;
  relaunchApp(): void;
  playSystemBeep(): void;
}
