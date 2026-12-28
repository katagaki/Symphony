//
//  SymphonyApp.swift
//  Symphony
//
//  Created by シン・ジャスティン on 2026/03/11.
//

import AppIntents
import GoogleSignIn
import SwiftUI

@main
struct SymphonyApp: App {
    @State private var authManager: AuthenticationManager
    @State private var play = PlayAuthorization()
    @State private var gitHub = GitHubAccount()

    init() {
        let authManager = AuthenticationManager()
        _authManager = State(initialValue: authManager)
        // Share the live accounts with App Intents so shortcuts act on the selected account.
        AppDependencyManager.shared.add(dependency: authManager)
        // Warm disk caches off the main thread so the first screen renders immediately from memory.
        AppListCache.shared.preload()
        LatestBuildCache.shared.preload()
        AppIconCache.shared.preload()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(authManager)
                .environment(play)
                .environment(gitHub)
                .onOpenURL { url in
                    if PlayAuthorization.configured { _ = GIDSignIn.sharedInstance.handle(url) }
                }
        }
    }
}
