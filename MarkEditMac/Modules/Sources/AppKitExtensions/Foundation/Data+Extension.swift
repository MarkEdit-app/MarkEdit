//
//  Data+Extension.swift
//
//  Created by cyan on 5/29/25.
//

import Foundation

public extension Data {
  func decodeToDataArray() -> [Data]? {
    try? PropertyListDecoder().decode([Data].self, from: self)
  }
}
