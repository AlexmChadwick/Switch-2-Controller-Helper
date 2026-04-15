//
//  Item.swift
//  Switch 2 Controller Helper
//
//  Created by Alex Chadwick on 4/15/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
