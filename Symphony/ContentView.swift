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

enum AppDestination: Hashable {
    case app(CiApp)
    case releases(CiApp)
    case build(BuildRunRoute)
}

private struct ServiceNavigation {
    var tab = ServiceTab.appStore
    var path: [AppDestination] = []
    var platforms = StorePlatforms()
    var playApp: PlayApp?
    var repositories: [String] = []

    var app: CiApp? {
        guard case .app(let app) = path.first else { return nil }
        return app
    }

    // The sidebar already represents the first element of the compact navigation path.
    var detailPath: [AppDestination] {
        get { tab == .appStore ? Array(path.dropFirst()) : [] }
        set {
            guard tab == .appStore, let app else { return }
            path = [.app(app)] + newValue
        }
    }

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
                path = [.app(app)]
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
    @Environment(PlayAuthorization.self) private var play
    @Environment(GitHubAccount.self) private var gitHub
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var namespace
    @State private var navigation = ServiceNavigation()
    @State private var showAccounts = ScreenshotScreen.current == .accounts
    @State private var apps: AppsManager?
    @State private var publishing = PlayPublishingSession()

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitView
            } else {
                tabs
            }
        }
        .modifier(SignInPresenter())
        .environment(\.accountsPresented, $showAccounts)
        .sheet(isPresented: $showAccounts) {
            AccountsView().modifier(SignInPresenter())
        }
        .environment(publishing)
        #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
        .task {
            guard authManager.isDemoMode, let screen = ScreenshotScreen.current else { return }
            gitHub.restore(demo: true)
            await loadApps()
            switch screen {
            case .play:
                navigation.tab = .googlePlay
                navigation.playApp = DemoData.playApps.first
            case .workflows:
                navigation.tab = .actions
                navigation.repositories = ["school-labs/club-radio"]
            default:
                navigation.path = screen.appPath(regular: horizontalSizeClass == .regular)
            }
        }
        #else
        .task(id: authManager.isDemoMode ? "demo" : authManager.selectedAccountID?.uuidString) {
            await loadApps()
        }
        .task(id: authManager.isDemoMode) {
            if !authManager.isDemoMode { await play.restore() }
        }
        .onChange(of: authManager.isDemoMode, initial: true) { previous, demo in
            gitHub.restore(demo: demo)
            if previous != demo {
                navigation = ServiceNavigation()
            }
        }
        .onChange(of: authManager.selectedAccountID) {
            navigation.path = []
        }
        .onChange(of: navigation.app) {
            navigation.platforms = StorePlatforms()
        }
        .onChange(of: play.selectedID, initial: true) {
            if !publishing.locked { navigation.playApp = nil }
            Task { await play.reload() }
        }
        .onChange(of: publishing.account?.isRemoved) {
            guard publishing.account?.isRemoved == true else { return }
            publishing.endEdit()
            navigation.playApp = nil
        }
        .onChange(of: publishing.account?.id) { previous, current in
            if current == nil, previous != play.selectedID { navigation.playApp = nil }
        }
        .onChange(of: gitHub.selectedID, initial: true) {
            navigation.repositories = []
            // Migrated credentials need a profile for the Accounts sheet.
            if gitHub.signedIn && gitHub.login == nil {
                Task { await gitHub.reload() }
            }
        }
        .onChange(of: gitHub.signedIn) {
            if !gitHub.signedIn { navigation.repositories = [] }
        }
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active else { return }
            authManager.reloadAccountsIfNeeded()
            gitHub.restore(demo: authManager.isDemoMode)
            if !authManager.isDemoMode { Task { await play.restore() } }
        }
        .onChange(of: horizontalSizeClass, initial: true) { previous, size in
            if previous == size, let screen = ScreenshotScreen.current {
                navigation.path = screen.appPath(regular: size == .regular)
            } else if let app = publishing.app {
                navigation.selection = .play(app)
            }
        }
        .onChange(of: pendingApp, initial: true) { _, app in
            guard let app else { return }
            navigation.selection = .app(app)
            IntentNavigator.shared.pendingApp = nil
        }
        #endif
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
        NavigationStack(path: $navigation.path) {
            AppsListView(namespace: namespace, appsManager: apps)
                .navigationDestination(for: AppDestination.self, destination: destination)
        }
    }

    @ViewBuilder private func destination(_ route: AppDestination) -> some View {
        switch route {
        case .app(let app):
            WorkflowsView(app: app)
                .navigationTransition(.zoom(sourceID: app.id, in: namespace))
        case .releases(let app):
            ReleasesView(app: app, platforms: $navigation.platforms)
        case .build(let route):
            BuildRunDetailView(app: route.app, buildRun: route.buildRun, previous: route.previous)
        }
    }

    private var splitView: some View {
        NavigationSplitView {
            ServiceSidebar(apps: apps, selection: $navigation.selection)
                .disabled(publishing.locked)
        } detail: {
            NavigationStack(path: $navigation.detailPath) {
                detail
                    .navigationDestination(for: AppDestination.self, destination: destination)
            }
            .id(navigation.selection)
        }
        .navigationSplitViewStyle(.balanced)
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
