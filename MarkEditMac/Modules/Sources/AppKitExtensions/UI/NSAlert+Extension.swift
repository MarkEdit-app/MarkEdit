//
//  NSAlert+Extension.swift
//
//  Created by cyan on 12/3/23.
//

import AppKit

public extension NSAlert {
  /**
   Optional minimum width for `markdownBody`.

   Must be set before assigning the `markdownBody` property.
   */
  var markdownContentWidth: Double? {
    get {
      objc_getAssociatedObject(self, &AssociatedObjects.markdownContentWidth) as? Double
    }
    set {
      objc_setAssociatedObject(
        self,
        &AssociatedObjects.markdownContentWidth,
        newValue,
        objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC
      )
    }
  }

  /**
   Set after adding buttons so the Markdown body fits the native alert layout.
   */
  var markdownBody: String? {
    get {
      objc_getAssociatedObject(self, &AssociatedObjects.markdownBody) as? String
    }
    set {
      objc_setAssociatedObject(
        self,
        &AssociatedObjects.markdownBody,
        newValue,
        objc_AssociationPolicy.OBJC_ASSOCIATION_RETAIN_NONATOMIC
      )

      updateAccessoryView(with: newValue ?? "")
    }
  }
}

// MARK: - Private

private extension NSAlert {
  final class MarkdownTextView: NSTextView {
    // Automatic focus scrolls long notes to their midpoint. Keep links and text selectable
    override var canBecomeKeyView: Bool {
      NSApp.isFullKeyboardAccessEnabled && super.canBecomeKeyView
    }
  }

  @MainActor
  private enum AssociatedObjects {
    static var markdownContentWidth: UInt8 = 0
    static var markdownBody: UInt8 = 0
  }

  private enum Constants {
    static let fontSize: Double = 12
    static let expandedWidth: Double = 320
    static let maxContentHeight: Double = 240
  }

  func updateAccessoryView(with markdown: String) {
    let textFont = NSFont.systemFont(ofSize: Constants.fontSize)
    let textColor = NSColor.labelColor
    let baseAttributes: [NSAttributedString.Key: Any] = [
      .font: textFont,
      .foregroundColor: textColor,
    ]

    let attributedText: NSAttributedString = {
      guard let data = markdown.data(using: .utf8), let string = try? NSAttributedString(
        markdown: data,
        options: .init(allowsExtendedAttributes: true, interpretedSyntax: .inlineOnlyPreservingWhitespace)
      ) else {
        return NSAttributedString(string: markdown, attributes: baseAttributes)
      }

      let parsed = NSMutableAttributedString(attributedString: string)
      parsed.styleMarkdown(baseAttributes: baseAttributes, font: textFont)
      return parsed
    }()

    // AppKit sizes the alert for the current language and button titles
    layout()

    let margins = window.contentView?.layoutMarginsGuide
    let width = max(margins?.frame.width ?? 220, markdownContentWidth ?? 0)
    installMarkdownView(for: attributedText, width: width)
    layout()

    // Tall accessories can switch AppKit to a wide panel with a narrow column of text
    if width < Constants.expandedWidth, let margins, margins.frame.width > ceil(width) {
      installMarkdownView(for: attributedText, width: Constants.expandedWidth)
    }
  }

  func installMarkdownView(for text: NSAttributedString, width: CGFloat) {
    let textView = MarkdownTextView()
    textView.textContainer?.lineFragmentPadding = 0
    textView.drawsBackground = false
    textView.isEditable = false
    textView.autoresizingMask = .width
    textView.textStorage?.setAttributedString(text)
    textView.frame.size.width = width
    textView.sizeToFit()

    let height = min(textView.frame.height, Constants.maxContentHeight)
    let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: width, height: height))
    scrollView.drawsBackground = false
    scrollView.documentView = textView
    scrollView.hasVerticalScroller = textView.frame.height > height

    // AppKit can leave a previously laid-out accessory visible behind its replacement
    accessoryView?.removeFromSuperview()
    accessoryView = scrollView
  }
}

private extension NSMutableAttributedString {
  /// Applies the base attributes and resolves Markdown bold into a concrete font.
  ///
  /// TextKit doesn't render inlinePresentationIntent, so strong emphasis needs a real bold font.
  func styleMarkdown(baseAttributes: [NSAttributedString.Key: Any], font: NSFont) {
    let fullRange = NSRange(location: 0, length: length)
    addAttributes(baseAttributes, range: fullRange)

    enumerateAttribute(.inlinePresentationIntent, in: fullRange) { value, range, _ in
      let intent: InlinePresentationIntent
      if let value = value as? InlinePresentationIntent {
        intent = value
      } else if let value = value as? NSNumber {
        intent = InlinePresentationIntent(rawValue: value.uintValue)
      } else {
        intent = []
      }

      if intent.contains(.stronglyEmphasized) {
        addAttribute(.font, value: font.boldVariant, range: range)
      }
    }
  }
}
