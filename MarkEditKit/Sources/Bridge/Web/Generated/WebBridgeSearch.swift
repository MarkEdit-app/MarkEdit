//
//  WebBridgeSearch.swift
//
//  Generated using https://github.com/microsoft/ts-gyb
//
//  Don't modify this file manually, it's auto generated.
//
//  To make changes, edit template files under /CoreEditor/src/@codegen

import WebKit
import MarkEditCore

@MainActor
public final class WebBridgeSearch {
  private weak var webView: WKWebView?

  init(webView: WKWebView) {
    self.webView = webView
  }

  public func setState(enabled: Bool, completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    let message = BridgeMessage(
      ("enabled", enabled)
    )

    webView?.invoke(path: "webModules.search.setState", message: message, completion: completion)
  }

  public func updateQuery(options: SearchOptions) async throws -> SearchCounterInfo {
    let message = BridgeMessage(
      ("options", options)
    )

    guard let webView else {
      throw WKWebView.InvokeError.unexpectedNil
    }

    return try await webView.invoke(path: "webModules.search.updateQuery", message: message)
  }

  public func updateHasSelection(completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    webView?.invoke(path: "webModules.search.updateHasSelection", completion: completion)
  }

  public func performOperation(operation: SearchOperation, completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    let message = BridgeMessage(
      ("operation", operation)
    )

    webView?.invoke(path: "webModules.search.performOperation", message: message, completion: completion)
  }

  public func findNext(search: String) async throws -> SearchNavigationResult {
    let message = BridgeMessage(
      ("search", search)
    )

    guard let webView else {
      throw WKWebView.InvokeError.unexpectedNil
    }

    return try await webView.invoke(path: "webModules.search.findNext", message: message)
  }

  public func findPrevious(search: String) async throws -> SearchNavigationResult {
    let message = BridgeMessage(
      ("search", search)
    )

    guard let webView else {
      throw WKWebView.InvokeError.unexpectedNil
    }

    return try await webView.invoke(path: "webModules.search.findPrevious", message: message)
  }

  public func replaceNext(completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    webView?.invoke(path: "webModules.search.replaceNext", completion: completion)
  }

  public func replaceAll(completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    webView?.invoke(path: "webModules.search.replaceAll", completion: completion)
  }

  public func selectAllOccurrences(completion: ((Result<Void, WKWebView.InvokeError>) -> Void)? = nil) {
    webView?.invoke(path: "webModules.search.selectAllOccurrences", completion: completion)
  }

  public func selectNextOccurrence() async throws -> Bool {
    guard let webView else {
      throw WKWebView.InvokeError.unexpectedNil
    }

    return try await webView.invoke(path: "webModules.search.selectNextOccurrence")
  }

  public func getCounterInfo() async throws -> SearchCounterInfo {
    guard let webView else {
      throw WKWebView.InvokeError.unexpectedNil
    }

    return try await webView.invoke(path: "webModules.search.getCounterInfo")
  }
}

public struct SearchOptions: Codable, Sendable {
  public var search: String
  public var caseSensitive: Bool
  public var diacriticInsensitive: Bool
  public var wholeWord: Bool
  public var literal: Bool
  public var regexp: Bool
  public var refocus: Bool
  public var replace: String?

  public init(search: String, caseSensitive: Bool, diacriticInsensitive: Bool, wholeWord: Bool, literal: Bool, regexp: Bool, refocus: Bool, replace: String?) {
    self.search = search
    self.caseSensitive = caseSensitive
    self.diacriticInsensitive = diacriticInsensitive
    self.wholeWord = wholeWord
    self.literal = literal
    self.regexp = regexp
    self.refocus = refocus
    self.replace = replace
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: BridgeFieldKey.self)
    search = try container.value("search")
    caseSensitive = try container.value("caseSensitive")
    diacriticInsensitive = try container.value("diacriticInsensitive")
    wholeWord = try container.value("wholeWord")
    literal = try container.value("literal")
    regexp = try container.value("regexp")
    refocus = try container.value("refocus")
    replace = try container.value("replace")
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: BridgeFieldKey.self)
    try container.encode(search, forKey: "search")
    try container.encode(caseSensitive, forKey: "caseSensitive")
    try container.encode(diacriticInsensitive, forKey: "diacriticInsensitive")
    try container.encode(wholeWord, forKey: "wholeWord")
    try container.encode(literal, forKey: "literal")
    try container.encode(regexp, forKey: "regexp")
    try container.encode(refocus, forKey: "refocus")
    try container.encode(replace, forKey: "replace")
  }
}

/// Info to show text like "1 of 3".
public struct SearchCounterInfo: Codable, Sendable {
  /// Total number of matched items
  public var numberOfItems: Int
  /// Index for the selected item, zero-based
  public var currentIndex: Int

  public init(numberOfItems: Int, currentIndex: Int) {
    self.numberOfItems = numberOfItems
    self.currentIndex = currentIndex
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: BridgeFieldKey.self)
    numberOfItems = try container.value("numberOfItems")
    currentIndex = try container.value("currentIndex")
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: BridgeFieldKey.self)
    try container.encode(numberOfItems, forKey: "numberOfItems")
    try container.encode(currentIndex, forKey: "currentIndex")
  }
}

public enum SearchOperation: String, Codable, Sendable {
  case selectAll = "selectAll"
  case selectAllInSelection = "selectAllInSelection"
  case replaceAll = "replaceAll"
  case replaceAllInSelection = "replaceAllInSelection"
}

public struct SearchNavigationResult: Codable, Sendable {
  public var hadSelectedMatch: Bool
  public var counter: SearchCounterInfo

  public init(hadSelectedMatch: Bool, counter: SearchCounterInfo) {
    self.hadSelectedMatch = hadSelectedMatch
    self.counter = counter
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: BridgeFieldKey.self)
    hadSelectedMatch = try container.value("hadSelectedMatch")
    counter = try container.value("counter")
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: BridgeFieldKey.self)
    try container.encode(hadSelectedMatch, forKey: "hadSelectedMatch")
    try container.encode(counter, forKey: "counter")
  }
}
