//
//  Switch_2_Controller_HelperApp.swift
//  Switch 2 Controller Helper
//
//  Single @main entry point — menu-bar-only app.

import SwiftUI

@main
struct Switch_2_Controller_HelperApp: App {

    @State private var controller = AppController()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(controller: controller)
        } label: {
            Label("Switch2Bridge", systemImage: controller.menuBarIcon)
        }
        .menuBarExtraStyle(.window)
    }
}
