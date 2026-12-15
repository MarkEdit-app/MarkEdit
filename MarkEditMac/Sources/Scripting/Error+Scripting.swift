//
//  Error+Scripting.swift
//  MarkEditMac
//
//  Created by Stephen Kaplan on 4/4/25.
//

import Foundation

enum ScriptingError: Error, LocalizedError {
  case missingCommand
  case missingArgument(_ name: String)
  case editorNotFound(_ documentName: String)
  case jsEvaluationError(_ error: NSError)
  case invalidDestination(_ fileURL: URL, document: EditorDocument)
  case extensionMismatch(expectedExtension: String, outputType: String)

  var code: Int {
    switch self {
    case .missingCommand:
      return NSCannotCreateScriptCommandError
    case .missingArgument:
      return NSArgumentEvaluationScriptError
    case .editorNotFound:
      return NSReceiverEvaluationScriptError
    case .jsEvaluationError(_: let error):
      return error.code // WKError.javaScriptExceptionOccurred -- 4
    case .invalidDestination:
      return NSArgumentsWrongScriptError
    case .extensionMismatch:
      return NSArgumentsWrongScriptError
    }
  }

  func localizedDescription() -> String {
    switch self {
    case .missingCommand:
      return Localized.Scripting.missingCommandErrorMessage
    case .missingArgument(_: let name):
      return Localized.Scripting.missingArgumentErrorMessage.formatted(name)
    case .editorNotFound(_: let documentName):
      return Localized.Scripting.editorNotFoundErrorMessage.formatted(documentName)
    case .jsEvaluationError(_: let error):
      guard let lineNumber = error.userInfo["WKJavaScriptExceptionLineNumber"] as? Int,
            let columnNumber = error.userInfo["WKJavaScriptExceptionColumnNumber"] as? Int,
            let errorMessage = error.userInfo["WKJavaScriptExceptionMessage"] as? String else {
        return Localized.Scripting.unknownJSErrorMessage
      }

      return Localized.Scripting.jsEvaluationErrorMessage.formatted(lineNumber, columnNumber, errorMessage)
    case let .invalidDestination(fileURL, document):
      let validTypes = document.writableTypes(for: .saveOperation)
      let validExtensions = validTypes.compactMap {
        document.fileNameExtension(forType: $0, saveOperation: .saveOperation)
      }

      return Localized.Scripting.invalidDestinationErrorMessage.formatted(fileURL.pathExtension, validExtensions.joined(separator: ", "))
    case let .extensionMismatch(expectedExtension, outputType):
      return Localized.Scripting.extensionMismatchErrorMessage.formatted(outputType, expectedExtension)
    }
  }

  func applyToCommand(_ command: NSScriptCommand) {
    command.scriptErrorNumber = code
    command.scriptErrorString = localizedDescription()
  }
}
