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

struct ContentView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var namespace
    @State private var path = ScreenshotScreen.current?.path ?? NavigationPath()
    @State private var selectedApp: CiApp? = ScreenshotScreen.current?.app
    @State private var detailPath = ScreenshotScreen.current?.detailPath ?? NavigationPath()
    @State private var tab = ServiceTab.appStore
    @State private var showAccounts = ScreenshotScreen.current == .accounts
    @State private var play = PlayAuthorization()
    @State private var gitHub = GitHubAccount()

    var body: some View {
        VStack(spacing: 0) {
            if horizontalSizeClass == .regular {
                servicePicker
                    .frame(maxWidth: .infinity)
                    .background(Color(uiColor: .systemGroupedBackground))
            }
            tabs
        }
        .environment(\.accountsPresented, $showAccounts)
        .sheet(isPresented: $showAccounts) { AccountsView() }
        .environment(play)
        .environment(gitHub)
        .task(id: authManager.isDemoMode) {
            if !authManager.isDemoMode { await play.restore() }
        }
        .task(id: authManager.isDemoMode) {
            gitHub.restore(demo: authManager.isDemoMode)
        }
        .task(id: gitHub.signedIn && !gitHub.demo && !authManager.isDemoMode) {
            if !authManager.isDemoMode { await gitHub.reload() }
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
            tab = .appStore
            if horizontalSizeClass == .regular {
                selectedApp = app
            } else {
                path = NavigationPath([app])
            }
            IntentNavigator.shared.pendingApp = nil
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            ForEach(ServiceTab.allCases, id: \.self) { service in
                Tab(service.rawValue, image: service.image, value: service) {
                    Group {
                        switch service {
                        case .appStore:
                            appleContent
                                .id(authManager.selectedAccountID)
                        case .googlePlay:
                            PlayView(demo: authManager.isDemoMode)
                                .id(authManager.isDemoMode)
                        case .actions:
                            ActionsView()
                                .id(authManager.isDemoMode)
                        }
                    }
                    .toolbarVisibility(horizontalSizeClass == .regular ? .hidden : .automatic, for: .tabBar)
                }
            }
        }
    }

    private var servicePicker: some View {
        ViewThatFits(in: .horizontal) {
            serviceButtons(showTitles: true)
            serviceButtons(showTitles: false)
        }
        .padding(3)
        .glassEffect()
        .padding(.vertical, 4)
    }

    private func serviceButtons(showTitles: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(ServiceTab.allCases, id: \.self) { service in
                Button {
                    tab = service
                } label: {
                    HStack(spacing: 8) {
                        Image(service.image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                        if showTitles { Text(service.rawValue) }
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(tab == service ? Color.accentColor : .primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .contentShape(Capsule())
                    .background {
                        if tab == service {
                            Capsule().fill(.quaternary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(service.rawValue)
                .accessibilityAddTraits(tab == service ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: true, vertical: false)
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
