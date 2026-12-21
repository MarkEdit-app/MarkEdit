//
//  EmptyStateView.swift
//
//  Created by cyan on 12/21/26.
//

import SwiftUI

public struct EmptyStateView: View {
  public static let opticalOffset: Double = 20
  private let message: String
  private let systemImage: String
  private let action: Button<Text>?

  public init(message: String, systemImage: String, action: Button<Text>? = nil) {
    self.message = message
    self.systemImage = systemImage
    self.action = action
  }

  public var body: some View {
    VStack(spacing: 10) {
      Image(systemName: systemImage)
        .resizable()
        .scaledToFit()
        .frame(width: 72, height: 56)
        .fontWeight(.light)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)

      Text(message)
        .foregroundStyle(.secondary)

      action
    }
    .padding()
  }
}
