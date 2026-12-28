//
//  AppResources.swift
//  MarkEditMac
//
//  Created by cyan on 12/31/22.
//

import Foundation
import MarkEditCore

// Xcode extracts both String(localized:) and LocalizedStringResource into Localizable.xcstrings.
// The choice is about when we need the translated text, not how translators provide it.
//
// For ordinary labels, use String(localized: ..., bundle: .appStrings). MarkEdit selects
// the language pack once at launch, so we can resolve each label when it's first used.
// Without a usable pack, .appStrings is just the main bundle.
//
// For format strings, keep a LocalizedStringResource and call .formatted(...) at the use site.
// For example, once "%d of %d" resolves to "%1$d/%2$d", we no longer have the original key
// to look up the pack's template. The resource preserves that key and lets us choose the
// built-in language explicitly if the translation is missing or invalid.
//
// Credential reads, raw-URL extension installs and language pack changes use built-in
// prompts. Keep them outside the files used by the "Export Language Pack Keys" build phase.
enum Localized {
  enum General {
    static let safeModeAppName = String(localized: "MarkEdit (Safe Mode)", bundle: .appStrings, comment: "App menu title when running without customizations")
    static let done = String(localized: "Done", bundle: .appStrings, comment: "Button title, confirm an action")
    static let cancel = String(localized: "Cancel", bundle: .appStrings, comment: "Button title, cancel an action")
    static let delete = String(localized: "Delete", bundle: .appStrings, comment: "Button title, confirm the deletion")
    static let previous = String(localized: "Previous", bundle: .appStrings, comment: "Button title, move to the previous item")
    static let next = String(localized: "Next", bundle: .appStrings, comment: "Button title, move to the next item")
    static let all = String(localized: "All", bundle: .appStrings, comment: "Button title, perform actions to all items")
    static let selected = String(localized: "Selected", bundle: .appStrings, comment: "General title that indicates something is selected")
    static let insertTab = String(localized: "Insert Tab", bundle: .appStrings, comment: "Insert a tab into the current editor")
    static let insertLineBreak = String(localized: "Insert Line Break", bundle: .appStrings, comment: "Insert a line break into the current editor")
  }

  enum Editor {
    static let controlCharacter = String(localized: "Control Character", bundle: .appStrings, comment: "Phrase used in CodeMirror to indicate control character")
    static let foldedLines = String(localized: "Folded Lines", bundle: .appStrings, comment: "Phrase used in CodeMirror to indicate folded lines")
    static let unfoldedLines = String(localized: "Unfolded Lines", bundle: .appStrings, comment: "Phrase used in CodeMirror to indicate unfolded lines")
    static let foldedCode = String(localized: "Folded Code", bundle: .appStrings, comment: "Phrase used in CodeMirror to indicated folded code")
    static let unfold = String(localized: "Unfold", bundle: .appStrings, comment: "Phrase used in CodeMirror to unfold a piece of text")
    static let foldLine = String(localized: "Fold Line", bundle: .appStrings, comment: "Phrase used in CodeMirror fold a line")
    static let unfoldLine = String(localized: "Unfold Line", bundle: .appStrings, comment: "Phrase used in CodeMirror to unfold a line")
    static let defaultLinkTitle = String(localized: "title", bundle: .appStrings, comment: "Default title used for link insertion")
    static let previewButtonTitle = String(localized: "Preview", bundle: .appStrings, comment: "Button title for code preview")
    static let previewDeprecationTitle = String(localized: "Enable Previews", bundle: .appStrings, comment: "Title inviting users to enable previews with an extension")
    static let previewDeprecationMessage = String(localized: "Add the Markdown View Modes extension for mixed, side-by-side, and overlay modes.", bundle: .appStrings, comment: "Message recommending the preview extension")
    static let getPreviewButtonTitle = String(localized: "Get Markdown View Modes", bundle: .appStrings, comment: "Button to get the preview extension")
    static let cmdClickToFollow = String(localized: "⌘-click to follow", bundle: .appStrings, comment: "Tooltip for links")
    static let cmdClickToToggleTodo = String(localized: "⌘-click to toggle todo", bundle: .appStrings, comment: "Tooltip for tasks")
    static let tableColumnName = String(localized: "Column", bundle: .appStrings, comment: "Column name for table creation")
    static let tableItemName = String(localized: "Item", bundle: .appStrings, comment: "Item name for table creation")
  }

  enum Workspace {
    static let noDocumentSelected = String(localized: "No document selected.", bundle: .appStrings, comment: "Empty editor pane in a folder window")
    static let showInFinder = String(localized: "Show in Finder", bundle: .appStrings, comment: "Show the selected sidebar items in Finder")
    static let openInNewTab = String(localized: "Open in New Tab", bundle: .appStrings, comment: "Open a file or folder in its own tab")
    static let openInNewWindow = String(localized: "Open in New Window", bundle: .appStrings, comment: "Open a file or folder in its own window")
    static let switchToTab = String(localized: "Switch to Tab", bundle: .appStrings, comment: "Select the tab already showing the sidebar item")
    static let bringWindowToFront = String(localized: "Bring Window to Front", bundle: .appStrings, comment: "Activate the window already showing the sidebar item")
    static let openExternally = String(localized: "Open Externally", bundle: .appStrings, comment: "Open a previewed file in its default application")
    static let openApp = LocalizedStringResource("Open %@", comment: "Open the selected application by filename")
    static let openInApp = LocalizedStringResource("Open in %@", comment: "Open a previewed file in the named default application")
    static let moveToTrash = String(localized: "Move to Trash", bundle: .appStrings, comment: "Move the selected sidebar items to the Trash")
    static let duplicate = String(localized: "Duplicate", bundle: .appStrings, comment: "Duplicate the selected sidebar items")
    static let newFile = String(localized: "New File", bundle: .appStrings, comment: "Create a file in the sidebar")
    static let newFolder = String(localized: "New Folder", bundle: .appStrings, comment: "Create a folder in the sidebar")
    static let untitledFolder = String(localized: "untitled folder", bundle: .appStrings, comment: "Default name for a new folder")
  }

  enum Bookmarks {
    static let addBookmarksPrompt = String(localized: "Add Bookmarks", bundle: .appStrings, comment: "Menu and button title to bookmark files and folders")
    static let addBookmarks = addBookmarksPrompt + "…" // Used as the menu item title
    static let accessMessage = String(localized: "Allow MarkEdit to access the selected files and folders.", bundle: .appStrings, comment: "Open panel message explaining bookmark access")
    static let revealInFinder = String(localized: "Reveal in Finder", bundle: .appStrings, comment: "Menu item to reveal a bookmarked file or folder")
    static let revokeBookmark = String(localized: "Revoke Bookmark", bundle: .appStrings, comment: "Menu item to remove a bookmark and release its access")
    static let revokeAll = String(localized: "Revoke All", bundle: .appStrings, comment: "Menu item to remove all bookmarks and release their access")
    static let unavailable = LocalizedStringResource("Unavailable Bookmark %d", comment: "Title for an unresolvable bookmark, numbered by its position")
  }

  enum Toolbar {
    static let tableOfContents = String(localized: "Table of Contents", bundle: .appStrings, comment: "Toolbar item to show table of contents")
    static let formatHeaders = String(localized: "Headers", bundle: .appStrings, comment: "Toolbar item to toggle heading levels")
    static let toggleBold = String(localized: "Bold", bundle: .appStrings, comment: "Toolbar item to toggle bold")
    static let toggleItalic = String(localized: "Italic", bundle: .appStrings, comment: "Toolbar item to toggle italic")
    static let toggleStrikethrough = String(localized: "Strikethrough", bundle: .appStrings, comment: "Toolbar item to toggle strikethrough")
    static let insertLink = String(localized: "Insert Link", bundle: .appStrings, comment: "Toolbar item to insert link")
    static let insertImage = String(localized: "Insert Image", bundle: .appStrings, comment: "Toolbar item to insert image")
    static let toggleList = String(localized: "Toggle List", bundle: .appStrings, comment: "Toolbar item to toggle bullet list")
    static let toggleBlockquote = String(localized: "Quote", bundle: .appStrings, comment: "Toolbar item to toggle blockquote")
    static let horizontalRule = String(localized: "Horizontal Rule", bundle: .appStrings, comment: "Toolbar item to insert horizontal rule")
    static let insertTable = String(localized: "Table", bundle: .appStrings, comment: "Toolbar item to insert table")
    static let insertCode = String(localized: "Insert Code", bundle: .appStrings, comment: "Toolbar item to insert code")
    static let textFormat = String(localized: "Text Format", bundle: .appStrings, comment: "Toolbar item to use text format menu")
    static let statistics = String(localized: "Statistics", bundle: .appStrings, comment: "Toolbar item to show statistics")
    static let shareDocument = String(localized: "Share this document", bundle: .appStrings, comment: "Toolbar item to share the document")
    static let copyPandocCommand = String(localized: "Copy Pandoc Command", bundle: .appStrings, comment: "Toolbar item to copy pandoc command")
    static let workspaceHistory = String(localized: "Go Back / Go Forward", bundle: .appStrings, comment: "Toolbar group for workspace file navigation")
    static let goBack = String(localized: "Go Back", bundle: .appStrings, comment: "Go to the previous file in workspace history")
    static let goForward = String(localized: "Go Forward", bundle: .appStrings, comment: "Go to the next file in workspace history")
  }

  enum Search {
    static let find = String(localized: "Find", bundle: .appStrings, comment: "Find mode in search menu")
    static let replace = String(localized: "Replace", bundle: .appStrings, comment: "Replace mode in search menu")
    static let caseSensitive = String(localized: "Case Sensitive", bundle: .appStrings, comment: "Toggle case sensitive search")
    static let diacriticInsensitive = String(localized: "Diacritic Insensitive", bundle: .appStrings, comment: "Toggle diacritic insensitive search")
    static let wholeWord = String(localized: "Whole Word", bundle: .appStrings, comment: "Toggle whole word search")
    static let literalSearch = String(localized: "Literal Search", bundle: .appStrings, comment: "Toggle literal search")
    static let regularExpression = String(localized: "Regular Expression", bundle: .appStrings, comment: "Toggle regular expression for search")
    static let searchActions = String(localized: "Search Actions", bundle: .appStrings, comment: "Search actions, like select all, select all in selection")
    static let selectAll = String(localized: "Select All", bundle: .appStrings, comment: "Select all occurrences")
    static let selectAllInSelection = String(localized: "Select All in Selection", bundle: .appStrings, comment: "Select all occurrences in selection")
    static let replaceAll = String(localized: "Replace All", bundle: .appStrings, comment: "Replace all occurrences")
    static let replaceAllInSelection = String(localized: "Replace All in Selection", bundle: .appStrings, comment: "Replace all occurrences in selection")
    static let recentSearches = String(localized: "Recent Searches", bundle: .appStrings, comment: "Menu item: recent searches")
    static let clearRecents = String(localized: "Clear Recents", bundle: .appStrings, comment: "Menu item: clear recents")
    static let findSelection = String(localized: "Find Selection", bundle: .appStrings, comment: "Menu item: use selection to find")
    static let selectAllOccurrences = String(localized: "Select All Occurrences", bundle: .appStrings, comment: "Menu item: select all occurrences")
    static let indexOfMatches = LocalizedStringResource("%d of %d", comment: "Index of matches, such as 1 of 3")
  }

  enum Document {
    static let openDocument = String(localized: "Open Document", bundle: .appStrings, comment: "Menu item: open an existing document")
    static let newDocument = String(localized: "New Document", bundle: .appStrings, comment: "Menu item: create a new document")
    static let gotoLineLabel = String(localized: "Go to Line", bundle: .appStrings, comment: "Placeholder text for goto line window")
    static let gotoLineHelp = String(localized: "Enter the line number and hit return", bundle: .appStrings, comment: "Help text for goto line window")
    static let fileExtension = String(localized: "File Extension:", bundle: .appStrings, comment: "Label for save panel accessory view (shorter than 'Filename Extension' to avoid save panel layout issues)")
    static let textEncoding = String(localized: "Text Encoding:", bundle: .appStrings, comment: "Label for save panel accessory view")
    static let showHiddenFiles = String(localized: "Show Hidden Files", bundle: .appStrings, comment: "Label for save panel accessory view")
  }

  enum Statistics {
    static let selection = String(localized: "Selection", bundle: .appStrings, comment: "Statistics mode: selection")
    static let document = String(localized: "Document", bundle: .appStrings, comment: "Statistics mode: full document")
    static let characters = String(localized: "Characters", bundle: .appStrings, comment: "Statistics label: count characters")
    static let words = String(localized: "Words", bundle: .appStrings, comment: "Statistics label: count words")
    static let sentences = String(localized: "Sentences", bundle: .appStrings, comment: "Statistics label: count sentences")
    static let paragraphs = String(localized: "Paragraphs", bundle: .appStrings, comment: "Statistics label: count paragraphs")
    static let comments = String(localized: "Comments", bundle: .appStrings, comment: "Statistics label: count comments")
    static let readTime = String(localized: "Read Time", bundle: .appStrings, comment: "Statistics label: count read time")
    static let fileSize = String(localized: "File Size", bundle: .appStrings, comment: "Statistics label: count file size")
  }

  enum Settings {
    // Editor
    static let editor = String(localized: "Editor", bundle: .appStrings, comment: "Window title for editor settings")
    static let font = String(localized: "Font:", bundle: .appStrings, comment: "Label for font settings")
    static let selectFont = String(localized: "Select…", bundle: .appStrings, comment: "Menu label for selecting fonts")
    static let systemDefault = String(localized: "System Default", bundle: .appStrings, comment: "System default font name")
    static let systemMono = String(localized: "System Mono", bundle: .appStrings, comment: "System mono font name")
    static let systemRounded = String(localized: "System Rounded", bundle: .appStrings, comment: "System rounded font name")
    static let systemSerif = String(localized: "System Serif", bundle: .appStrings, comment: "System serif font name")
    static let openFontPanel = String(localized: "Open Font Panel…", bundle: .appStrings, comment: "Menu item for selecting custom fonts")
    static let lightTheme = String(localized: "Light Theme:", bundle: .appStrings, comment: "Light theme for the editor")
    static let darkTheme = String(localized: "Dark Theme:", bundle: .appStrings, comment: "Dark theme for the editor")
    static let lightThemes = String(localized: "Light Themes", bundle: .appStrings, comment: "Light theme section title")
    static let darkThemes = String(localized: "Dark Themes", bundle: .appStrings, comment: "Dark theme section title")
    static let getMoreThemes = String(localized: "Get More Themes…", bundle: .appStrings, comment: "Open the theme catalog from the theme picker")
    static let displayOptions = String(localized: "Show:", bundle: .appStrings, comment: "Label for display options")
    static let lineNumbers = String(localized: "Line numbers", bundle: .appStrings, comment: "Option to show line numbers")
    static let activeLineIndicator = String(localized: "Active line indicator", bundle: .appStrings, comment: "Option to show active line indicator")
    static let selectionStatus = String(localized: "Selection status", bundle: .appStrings, comment: "Option to show selection status")
    static let renderInvisibles = String(localized: "Render Invisibles:", bundle: .appStrings, comment: "Label for invisibles behavior setting")
    static let never = String(localized: "Never", bundle: .appStrings, comment: "Never show invisibles")
    static let selection = String(localized: "Selection", bundle: .appStrings, comment: "Show invisibles for selected ranges")
    static let trailing = String(localized: "Trailing", bundle: .appStrings, comment: "Show trailing invisibles")
    static let always = String(localized: "Always", bundle: .appStrings, comment: "Always show invisibles")
    static let editBehavior = String(localized: "Edit Behavior:", bundle: .appStrings, comment: "Editor behavior like focus mode and typewriter mode")
    static let typewriterModeTitle = String(localized: "Keep caret in the middle", bundle: .appStrings, comment: "Explanation for typewriter mode")
    static let focusModeTitle = String(localized: "Dim inactive lines", bundle: .appStrings, comment: "Explanation for focus mode")
    static let lineWrappingLabel = String(localized: "Line Wrapping:", bundle: .appStrings, comment: "Label for line wrapping option")
    static let lineWrappingDescription = String(localized: "Wrap lines to editor width", bundle: .appStrings, comment: "Explanation for line wrapping option")
    static let lineHeight = String(localized: "Line Height:", bundle: .appStrings, comment: "Label for line height option")
    static let tightHeight = String(localized: "Tight", bundle: .appStrings, comment: "Tight line spacing")
    static let normalHeight = String(localized: "Normal", bundle: .appStrings, comment: "Normal line spacing")
    static let relaxedHeight = String(localized: "Relaxed", bundle: .appStrings, comment: "Relaxed line spacing")
    static let tabKeyBehavior = String(localized: "Tab Key:", bundle: .appStrings, comment: "Label for tab key behavior settings")
    static let insertsTab = String(localized: "Inserts tab character", bundle: .appStrings, comment: "Default tab key behavior")
    static let insertsTwoSpaces = String(localized: "Inserts 2 spaces", bundle: .appStrings, comment: "Press tab key to insert 2 spaces")
    static let insertsFourSpaces = String(localized: "Inserts 4 spaces", bundle: .appStrings, comment: "Press tab key to insert 4 spaces")
    static let indentsMore = String(localized: "Indents more", bundle: .appStrings, comment: "Press tab key to indent more")
    static let indentUnit = String(localized: "Prefer Indent Using:", bundle: .appStrings, comment: "Label for indent unit settings")
    static let twoSpaces = String(localized: "2 spaces", bundle: .appStrings, comment: "Use 2 spaces as the indent unit")
    static let fourSpaces = String(localized: "4 spaces", bundle: .appStrings, comment: "Use 4 spaces as the indent unit")
    static let oneTab = String(localized: "1 tab", bundle: .appStrings, comment: "Use 1 tab as the indent unit")
    static let twoTabs = String(localized: "2 tabs", bundle: .appStrings, comment: "Use 2 tabs as the indent unit")

    // Assistant
    static let assistant = String(localized: "Assistant", bundle: .appStrings, comment: "Window title for assistant settings")
    static let formatFiles = String(localized: "Format Files:", bundle: .appStrings, comment: "Label for file formatting options")
    static let insertFinalNewline = String(localized: "Insert final newline", bundle: .appStrings, comment: "Option for inserting newline at end of file")
    static let trimTrailingWhitespace = String(localized: "Trim trailing whitespace", bundle: .appStrings, comment: "Option for trimming trailing whitespaces")
    static let fileFormattingHint = String(localized: "Format when saving files.", bundle: .appStrings, comment: "Hint for format files on save")
    static let completion = String(localized: "Completion:", bundle: .appStrings, comment: "Label for word completion options")
    static let wordsInDocument = String(localized: "Words in document", bundle: .appStrings, comment: "Option for words in documents suggestion")
    static let standardWords = String(localized: "Standard words", bundle: .appStrings, comment: "Option for standard words suggestion")
    static let guessedWords = String(localized: "Guessed words", bundle: .appStrings, comment: "Option for guessed words suggestion")
    static let completionHint = String(localized: "Press ⌥ ⎋ to show the panel.", bundle: .appStrings, comment: "Hint for using word completion")
    static let autocomplete = String(localized: "Autocomplete:", bundle: .appStrings, comment: "Label for autocomplete options")
    static let inlinePredictions = String(localized: "Inline Predictions", bundle: .appStrings, comment: "Whether to allow inline predictions")
    static let suggestWhileTyping = String(localized: "Suggest while typing", bundle: .appStrings, comment: "Whether to suggest while typing")

    // General
    static let general = String(localized: "General", bundle: .appStrings, comment: "Window title for general settings")
    static let appearance = String(localized: "Appearance:", bundle: .appStrings, comment: "Appearance for the app")
    static let system = String(localized: "System", bundle: .appStrings, comment: "Follow the system appearance")
    static let light = String(localized: "Light", bundle: .appStrings, comment: "Always use light mode for the app")
    static let dark = String(localized: "Dark", bundle: .appStrings, comment: "Always use dark mode for the app")
    static let newWindowBehavior = String(localized: "New Window Behavior:", bundle: .appStrings, comment: "Behavior when creating new windows")
    static let windowRestoration = String(localized: "Window Restoration:", bundle: .appStrings, comment: "Label for window restoration options")
    static let quitAlwaysKeepsWindows = String(localized: "Quit always keeps windows", bundle: .appStrings, comment: "Whether to keep windows when quit the app")
    static let newFilenameExtension = String(localized: "New Filename Extension:", bundle: .appStrings, comment: "Filename extension for new files")
    static let defaultTextEncoding = String(localized: "Default Text Encoding:", bundle: .appStrings, comment: "Text encoding for opening and saving files")
    static let defaultLineEndings = String(localized: "Default Line Endings:", bundle: .appStrings, comment: "Line endings for creating new files")
    static let macOSLineEndings = String(localized: "macOS / Unix (LF)", bundle: .appStrings, comment: "Line endings used on macOS and Unix")
    static let windowsLineEndings = String(localized: "Windows (CRLF)", bundle: .appStrings, comment: "Line endings used on Windows")
    static let classicMacLineEndings = String(localized: "Classic Mac OS (CR)", bundle: .appStrings, comment: "Line endings used on Classic Mac OS")

    // Window
    static let window = String(localized: "Window", bundle: .appStrings, comment: "Window title for window settings")
    static let toolbarMode = String(localized: "Toolbar Mode:", bundle: .appStrings, comment: "Label for window toolbar mode")
    static let normalMode = String(localized: "Normal", bundle: .appStrings, comment: "Normal mode for window toolbar")
    static let compactMode = String(localized: "Compact", bundle: .appStrings, comment: "Compact mode for window toolbar")
    static let hiddenMode = String(localized: "Hidden", bundle: .appStrings, comment: "Hidden mode for window toolbar")
    static let tabbingMode = String(localized: "Tabbing Mode:", bundle: .appStrings, comment: "Label for window tabbing mode settings")
    static let automatic = String(localized: "Automatic", bundle: .appStrings, comment: "Automatic window tabbing mode")
    static let preferred = String(localized: "Preferred", bundle: .appStrings, comment: "Preferred window tabbing mode")
    static let disallowed = String(localized: "Disallowed", bundle: .appStrings, comment: "Disallowed window tabbing mode")
    static let reduceTransparencyLabel = String(localized: "Reduce Transparency:", bundle: .appStrings, comment: "Label for the option to reduce window transparency")
    static let reduceTransparencyDescription = String(localized: "Remove the toolbar blur", bundle: .appStrings, comment: "Explanation for the option to reduce window transparency")
  }

  enum FileVersion {
    static let revertTitle = String(localized: "Revert to This Version", bundle: .appStrings, comment: "Title for button to select a file version")
    static let modeTitles = [
      String(localized: "Diff Lines", bundle: .appStrings, comment: "Diff by lines"),
      String(localized: "Diff Words", bundle: .appStrings, comment: "Diff by words"),
      String(localized: "Diff Chars", bundle: .appStrings, comment: "Diff by characters"),
    ]
    static let noVersionsTitle = String(localized: "No versions match the specified condition.", bundle: .appStrings, comment: "Alert title for no versions found")
    static let deleteVersionsTitle = String(localized: "Delete previous versions?", bundle: .appStrings, comment: "Alert title to confirm deleting previous file versions")
    static let versionCountFormat = LocalizedStringResource("Number of versions to delete: %d", comment: "Number of previous file versions to delete")
    static let cannotBeUndone = String(localized: "This action cannot be undone.", bundle: .appStrings, comment: "Alert message for cannot undo")
  }

  enum Scripting {
    static let missingCommandErrorMessage = String(localized: "Couldn’t find a command to handle incoming Apple Event.", bundle: .appStrings, comment: "Script error when MarkEdit has no command to handle the incoming Apple Event")
    static let missingArgumentErrorMessage = LocalizedStringResource("Argument “%@” not found in event descriptor, the descriptor is likely malformed.", comment: "Script error when a command argument is missing due to a corrupted Apple Event")
    static let editorNotFoundErrorMessage = LocalizedStringResource("No editor for document “%@” found.", comment: "Script error when MarkEdit cannot find the editor view to run document commands in")
    static let jsEvaluationErrorMessage = LocalizedStringResource("JavaScript evaluation failed at line %d, column %d: %@", comment: "Script error when JavaScript evaluation raises a detailed error")
    static let unknownJSErrorMessage = String(localized: "JavaScript evaluation failed for an unknown reason.", bundle: .appStrings, comment: "Script error when JavaScript evaluation raises an error with no details")
    static let invalidDestinationErrorMessage = LocalizedStringResource("Cannot export files with extension “%@”, supported extensions: %@.", comment: "Script error when attempting to save files with an unsupported extension")
    static let extensionMismatchErrorMessage = LocalizedStringResource("Wrong file extension for type “%@”, use “.%@” instead.", comment: "Script save error when the path extension does not match the output type")
  }

  enum Updater {
    static let upToDateTitle = String(localized: "You’re up-to-date!", bundle: .appStrings, comment: "Title for the up-to-date info")
    static let upToDateMessage = LocalizedStringResource("MarkEdit %@ is currently the latest version.", comment: "Message for the up-to-date info")
    static let updateAvailableTitle = LocalizedStringResource("MarkEdit %@ is available!", comment: "Title for new version available")
    static let updateFailedTitle = String(localized: "Failed to get the update.", bundle: .appStrings, comment: "Title for failed to get the update")
    static let updateFailedMessage = String(localized: "Please check your network connection or get the latest release from the version history.", bundle: .appStrings, comment: "Message for failed to get the update")
    static let needsOSUpdateMessage = LocalizedStringResource("This release requires macOS %@ or later and cannot be installed without upgrading your operating system.", comment: "Message for minimum required OS version")
    static let updateToMenuTitle = LocalizedStringResource("↑  Update to %@", comment: "Menu title format for a new version available")
    static let downloadingMenuTitle = LocalizedStringResource("Downloading%@", comment: "Menu title format for the update download, the placeholder is an animated ellipsis")
    static let updateReadyTitle = LocalizedStringResource("MarkEdit %@ is ready to install!", comment: "Title for a downloaded update waiting to be installed")
    static let updateReadyMessage = String(localized: "The update will be applied the next time MarkEdit launches.", bundle: .appStrings, comment: "Message for a downloaded update waiting to be installed")
    static let updateReadyMenuTitle = LocalizedStringResource("↑  %@ is ready", comment: "Menu title format for a downloaded update waiting to be installed")
    static let releaseNotesTitle = LocalizedStringResource("What’s new in %@", comment: "Title for the release notes of an installed or staged update")
    static let installFailedTitle = String(localized: "Failed to install the update.", bundle: .appStrings, comment: "Title for failed to install the update")
    static let installFailedMessage = String(localized: "Please try again later or get the latest release from the version history.", bundle: .appStrings, comment: "Message for failed to install the update")
    static let updateNow = String(localized: "Update Now", bundle: .appStrings, comment: "Title for the \"Update Now\" button")
    static let restartNow = String(localized: "Restart Now", bundle: .appStrings, comment: "Title for the \"Restart Now\" button")
    static let installOnQuit = String(localized: "Install on Quit", bundle: .appStrings, comment: "Title for declining an immediate restart, the staged update is applied on quit")
    static let viewReleaseDetails = String(localized: "View Release Details…", bundle: .appStrings, comment: "Menu title that brings up the update dialog, where the release notes and actions live")
    static let viewReleasePage = String(localized: "View Release Page", bundle: .appStrings, comment: "Title for the \"View Release Page\" button")
    static let notNow = String(localized: "Not Now", bundle: .appStrings, comment: "Title for the \"Not Now\" button")
    static let remindMeLater = String(localized: "Remind Me Later", bundle: .appStrings, comment: "Title for the \"Remind Me Later\" button")
    static let skipThisVersion = String(localized: "Skip This Version", bundle: .appStrings, comment: "Title for the \"Skip This Version\" button")
    static let disableUpdateChecks = String(localized: "Disable Update Checks", bundle: .appStrings, comment: "Title for the \"Disable Update Checks\" button")
    static let checkVersionHistory = String(localized: "Check Version History", bundle: .appStrings, comment: "Title for the \"Check Version History\" button")
  }
}

// Icon set used in the app: https://developer.apple.com/sf-symbols/
//
// Note: double check availability and deployment target before adding new icons
enum Icons {
  static let appleTerminal = "apple.terminal"
  static let arrowDownCircle = "arrow.down.circle"
  static let arrowUturnBackwardCircle = "arrow.uturn.backward.circle"
  static let bell = "bell"
  static let bold = "bold"
  static let characterCursorIbeam = "character.cursor.ibeam"
  static let chartPie = "chart.pie"
  static let checkmarkSeal = "checkmark.seal.fill"
  static let chevronBackward = "chevron.backward"
  static let chevronForward = "chevron.forward"
  static let clock = "clock"
  static let cupAndHeatWaves = "cup.and.heat.waves"
  static let curlybracesSquare = "curlybraces.square"
  static let doc = "doc"
  static let ellipsisCircle = "ellipsis.circle"
  static let eye = "eye"
  static let gearshape = "gearshape"
  static let italic = "italic"

  static let interfaceWindow = if #available(anyAppleOS 27.0, *) {
    "interface.window"
  } else {
    "macwindow"
  }

  static let interfaceWindowOnRectangle = if #available(anyAppleOS 27.0, *) {
    "interface.window.on.rectangle"
  } else {
    "macwindow.on.rectangle"
  }

  static let laurelLeading = "laurel.leading"
  static let laurelLeadingLaurelTrailing = "laurel.leading.laurel.trailing"
  static let laurelTrailing = "laurel.trailing"
  static let lightbulbMaxFill = "lightbulb.max.fill"
  static let link = "link"
  static let listBullet = "list.bullet"
  static let listBulletRectangle = "list.bullet.rectangle"

  static let numberSign = if #available(anyAppleOS 27.0, *) {
    "number.sign"
  } else {
    "number"
  }

  static let paintpalette = "paintpalette"
  static let photo = "photo"
  static let puzzlepieceExtension = "puzzlepiece.extension"
  static let restart = "restart"
  static let shippingbox = "shippingbox"
  static let signpostRight = "signpost.right"
  static let sparkles = "sparkles"
  static let squareAndArrowUp = "square.and.arrow.up"
  static let squareSplit1x2 = "square.split.1x2"
  static let strikethrough = "strikethrough"
  static let tablecells = "tablecells"
  static let textBookClosed = "text.book.closed"
  static let textQuote = "text.quote"
  static let textformat = "textformat"
  static let wandAndSparkles = "wand.and.sparkles"
  static let wrenchAndScrewdriver = "wrench.and.screwdriver"
}

extension EditorLocalizable {
  static var main: Self {
    EditorLocalizable(
      controlCharacter: Localized.Editor.controlCharacter,
      foldedLines: Localized.Editor.foldedLines,
      unfoldedLines: Localized.Editor.unfoldedLines,
      foldedCode: Localized.Editor.foldedCode,
      unfold: Localized.Editor.unfold,
      foldLine: Localized.Editor.foldLine,
      unfoldLine: Localized.Editor.unfoldLine,
      previewButtonTitle: Localized.Editor.previewButtonTitle,
      cmdClickToFollow: Localized.Editor.cmdClickToFollow,
      cmdClickToToggleTodo: Localized.Editor.cmdClickToToggleTodo
    )
  }
}
