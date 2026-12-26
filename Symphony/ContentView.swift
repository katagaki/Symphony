//
//  ContentView.swift
//  Symphony
//
//  Created by シン・ジャスティン on 2026/03/11.
//

import SwiftUI

struct ContentView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var namespace
    @State private var path = ScreenshotScreen.current?.path ?? NavigationPath()
    @State private var selectedApp: CiApp? = ScreenshotScreen.current?.app
    @State private var detailPath = ScreenshotScreen.current?.detailPath ?? NavigationPath()

    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            Tab("App Store", systemImage: "app.badge", value: 0) {
                appleContent
                    .id(authManager.selectedAccountID)
            }
            Tab("Google Play", systemImage: "play.fill", value: 1) {
                PlayView()
            }
            Tab("Actions", systemImage: "gearshape.2", value: 2) {
                ActionsView()
            }
        }
        .onChange(of: authManager.selectedAccountID) {
            path = NavigationPath()
            selectedApp = nil
            detailPath = NavigationPath()
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                authManager.reloadAccountsIfNeeded()
            }
        }
        .onChange(of: IntentNavigator.shared.pendingApp, initial: true) { _, app in
            guard let app, authManager.isAuthenticated else { return }
            tab = 0
            if horizontalSizeClass == .regular {
                selectedApp = app
            } else {
                path = NavigationPath([app])
            }
            IntentNavigator.shared.pendingApp = nil
        }
    }

    private var appleContent: some View {
        Group {
            if authManager.isAuthenticated {
                if horizontalSizeClass == .regular {
                    splitView
                } else {
                    stackView
                }
            } else {
                OnboardingView()
            }
        }

    }

    private var stackView: some View {
        NavigationStack(path: $path) {
            AppsListView(namespace: namespace)
                .navigationDestination(for: CiApp.self) { app in
                    WorkflowsView(app: app)
                        .navigationTransition(.zoom(sourceID: app.id, in: namespace))
                }
                .navigationDestination(for: BuildRunRoute.self) { route in
                    BuildRunDetailView(app: route.app, buildRun: route.buildRun, previous: route.previous)
                }
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            AppsListView(namespace: namespace, selection: $selectedApp)
        } detail: {
            NavigationStack(path: $detailPath) {
                Group {
                    if let selectedApp {
                        WorkflowsView(app: selectedApp)
                            .id(selectedApp.id)
                    } else {
                        ContentUnavailableView(
                            "Apps.NoSelection",
                            systemImage: "app.dashed",
                            description: Text("Apps.NoSelectionDescription")
                        )
                    }
                }
                .navigationDestination(for: BuildRunRoute.self) { route in
                    BuildRunDetailView(app: route.app, buildRun: route.buildRun, previous: route.previous)
                }
            }
        }
        .onChange(of: selectedApp) {
            detailPath = NavigationPath()
        }
        .onChange(of: authManager.selectedAccountID) {
            selectedApp = nil
        }
    }
}
