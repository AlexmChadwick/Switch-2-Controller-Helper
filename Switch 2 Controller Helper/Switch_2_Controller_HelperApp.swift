//
//  Switch_2_Controller_HelperApp.swift
//  Switch 2 Controller Helper
//
//  Created by Alex Chadwick on 4/15/26.
//

import SwiftUI
import SwiftData

@main
struct Switch_2_Controller_HelperApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Item.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            fatalError("Could not create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }
}
