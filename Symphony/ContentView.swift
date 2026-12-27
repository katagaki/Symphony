//
//  ContentView.swift
//  Symphony
//
//  Created by シン・ジャスティン on 2026/03/11.
//

import SwiftUI

enum ServiceTab: String, CaseIterable, Identifiable {
    case appStore = "iOS"
    case googlePlay = "Android"
    case actions = "Actions"

    var id: Self { self }

    var image: String {
        switch self {
        case .appStore: "AppStoreMark"
        case .googlePlay: "GooglePlayMark"
        case .actions: "GitHubActionsMark"
        }
    }
}

enum SidebarItem: Hashable {
    case app(CiApp)
    case play(PlayApp)
    case repository(String)
}

private struct ServiceNavigation {
    var tab = ServiceTab.appStore
    var app: CiApp? = ScreenshotScreen.current?.app
    var playApp: PlayApp?
    var repositories: [String] = []

    var selection: SidebarItem? {
        get {
            switch tab {
            case .appStore: app.map(SidebarItem.app)
            case .googlePlay: playApp.map(SidebarItem.play)
            case .actions: repositories.last.map(SidebarItem.repository)
            }
        }
        set {
            switch newValue {
            case .app(let app):
                tab = .appStore
                self.app = app
            case .play(let app):
                tab = .googlePlay
                playApp = app
            case .repository(let name):
                tab = .actions
                repositories = [name]
            case nil:
                break
            }
        }
    }
}

struct ContentView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var namespace
    @State private var navigation = ServiceNavigation()
    @State private var path = ScreenshotScreen.current?.path ?? NavigationPath()
    @State private var detailPath = ScreenshotScreen.current?.detailPath ?? NavigationPath()
    @State private var showAccounts = ScreenshotScreen.current == .accounts
    @State private var apps: AppsManager?
    @State private var play = PlayAuthorization()
    @State private var publishing = PlayPublishingSession()
    @State private var gitHub = GitHubAccount()

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitView
            } else {
                tabs
            }
        }
        .environment(\.accountsPresented, $showAccounts)
        .sheet(isPresented: $showAccounts) { AccountsView() }
        .environment(play)
        .environment(publishing)
        .environment(gitHub)
        .task(id: authManager.isDemoMode ? "demo" : authManager.selectedAccountID?.uuidString) {
            await loadApps()
        }
        .task(id: authManager.isDemoMode) {
            if !authManager.isDemoMode { await play.restore() }
        }
        .onChange(of: authManager.isDemoMode, initial: true) { previous, demo in
            gitHub.restore(demo: demo)
            if previous != demo {
                navigation = ServiceNavigation(app: nil)
                path = NavigationPath()
                detailPath = NavigationPath()
            }
        }
        .task(id: gitHub.signedIn && !gitHub.demo) {
            await gitHub.reload()
        }
        .onChange(of: authManager.selectedAccountID) {
            navigation.app = nil
            path = NavigationPath()
        }
        .onChange(of: play.signedIn) {
            if !play.signedIn { navigation.playApp = nil }
        }
        .onChange(of: gitHub.signedIn) {
            if !gitHub.signedIn { navigation.repositories = [] }
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { authManager.reloadAccountsIfNeeded() }
        }
        .onChange(of: horizontalSizeClass) {
            if let package = publishing.app {
                navigation.selection = .play(package)
            }
            if horizontalSizeClass == .compact {
                path = navigation.app.map { NavigationPath([$0]) } ?? NavigationPath()
            }
        }
        .onChange(of: pendingApp, initial: true) { _, app in
            guard let app else { return }
            navigation.selection = .app(app)
            path = NavigationPath([app])
            detailPath = NavigationPath()
            IntentNavigator.shared.pendingApp = nil
        }
    }

    private var pendingApp: CiApp? {
        guard authManager.isAuthenticated, !publishing.locked else { return nil }
        return IntentNavigator.shared.pendingApp
    }

    private func loadApps() async {
        let manager: AppsManager
        if authManager.isDemoMode {
            manager = AppsManager(demoMode: true)
        } else if let api = authManager.api {
            manager = AppsManager(api: api, accountID: authManager.selectedAccount?.id.uuidString)
        } else {
            apps = nil
            return
        }
        apps = manager
        await manager.loadApps()
    }

    private var tabs: some View {
        TabView(selection: $navigation.tab) {
            ForEach(ServiceTab.allCases) { service in
                Tab(service.rawValue, image: service.image, value: service) {
                    switch service {
                    case .appStore:
                        if authManager.isAuthenticated {
                            stackView.id(authManager.selectedAccountID)
                        } else {
                            OnboardingView()
                        }
                    case .googlePlay:
                        PlayView(demo: authManager.isDemoMode, selection: $navigation.playApp)
                            .id(authManager.isDemoMode)
                    case .actions:
                        ActionsView(path: $navigation.repositories)
                            .id(authManager.isDemoMode)
                    }
                }
            }
        }
    }

    private var stackView: some View {
        NavigationStack(path: $path) {
            AppsListView(namespace: namespace, appsManager: apps)
                .navigationDestination(for: CiApp.self) { app in
                    WorkflowsView(app: app)
                        .onAppear { navigation.app = app }
                        .navigationTransition(.zoom(sourceID: app.id, in: namespace))
                }
                .navigationDestination(for: BuildRunRoute.self) { route in
                    BuildRunDetailView(app: route.app, buildRun: route.buildRun, previous: route.previous)
                }
        }
        .onChange(of: path.count) {
            if path.isEmpty { navigation.app = nil }
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            ServiceSidebar(apps: apps, selection: $navigation.selection)
                .disabled(publishing.locked)
        } detail: {
            NavigationStack(path: $detailPath) {
                detail
                    .navigationDestination(for: BuildRunRoute.self) { route in
                        BuildRunDetailView(app: route.app, buildRun: route.buildRun, previous: route.previous)
                    }
            }
            .id(navigation.selection)
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: navigation.selection) { detailPath = NavigationPath() }
    }

    @ViewBuilder private var detail: some View {
        switch navigation.selection {
        case .app(let app):
            WorkflowsView(app: app)
        case .play(let app):
            if authManager.isDemoMode {
                DemoPlayTracks(app: app)
            } else {
                PlayDetailView(app: app)
            }
        case .repository(let name):
            RepositoryView(name: name)
        case nil:
            if authManager.isAuthenticated || play.signedIn || gitHub.signedIn {
                ContentUnavailableView("Select an App or Repository", systemImage: "sidebar.left")
            } else if play.loading || gitHub.restoring {
                ProgressView()
            } else {
                welcome
            }
        }
    }

    private var welcome: some View {
        ContentUnavailableView {
            Label {
                Text("Onboarding.Title")
            } icon: {
                Image(decorative: "ForgeAnvil")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .foregroundStyle(.tint)
            }
        } description: {
            Text("Sign in to see your apps and repositories.")
        } actions: {
            Button("Accounts.Manage") { showAccounts = true }
                .buttonStyle(.borderedProminent)
            Button("Onboarding.DemoMode") { authManager.enterDemoMode() }
                .buttonStyle(.borderless)
        }
    }
}
