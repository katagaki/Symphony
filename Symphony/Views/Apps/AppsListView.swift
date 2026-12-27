import SwiftUI

enum AppSortOrder: CaseIterable {
    case name
    case bundleId

    var localizedName: String {
        switch self {
        case .name: return String(localized: "Apps.Sort.Name")
        case .bundleId: return String(localized: "Apps.Sort.BundleID")
        }
    }

    func filtered(_ apps: [CiApp], matching search: String) -> [CiApp] {
        let key: KeyPath<CiApp.Attributes, String> = self == .name ? \.name : \.bundleId
        return apps.filter {
            search.isEmpty || $0.attributes.name.localizedCaseInsensitiveContains(search) ||
                $0.attributes.bundleId.localizedCaseInsensitiveContains(search)
        }.sorted {
            $0.attributes[keyPath: key].localizedCaseInsensitiveCompare(
                $1.attributes[keyPath: key]
            ) == .orderedAscending
        }
    }

    func filtered(_ apps: [PlayApp], matching search: String) -> [PlayApp] {
        let key: KeyPath<PlayApp, String> = self == .name ? \.name : \.packageName
        return apps.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) ||
                $0.packageName.localizedCaseInsensitiveContains(search)
        }.sorted { $0[keyPath: key].localizedCaseInsensitiveCompare($1[keyPath: key]) == .orderedAscending }
    }
}

enum AppsViewMode: String, CaseIterable {
    case list
    case grid

    var localizedName: String {
        switch self {
        case .list: return String(localized: "Apps.View.List")
        case .grid: return String(localized: "Apps.View.Grid")
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

struct AppsListView: View {
    let namespace: Namespace.ID
    let appsManager: AppsManager?
    @State private var sortOrder: AppSortOrder = .name
    @State private var searchText = ""
    @State private var forceRefreshIcons = false
    @AppStorage("appsViewMode") private var viewMode: AppsViewMode = .list
    @Environment(\.openURL) private var openURL

    private var filteredAndSortedApps: [CiApp] {
        sortOrder.filtered(appsManager?.apps ?? [], matching: searchText)
    }

    var body: some View {
        Group {
            if let manager = appsManager {
                if manager.isLoading && manager.apps.isEmpty {
                    ProgressView("Apps.Loading")
                } else if let error = manager.error, manager.apps.isEmpty {
                    ContentUnavailableView {
                        Label("Apps.FailedToLoad", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Shared.Retry") {
                            Task { await manager.loadApps() }
                        }
                    }
                } else if manager.apps.isEmpty {
                    ContentUnavailableView(
                        "Apps.NoApps",
                        systemImage: "app.dashed",
                        description: Text("Apps.NoAppsDescription")
                    )
                } else {
                    switch viewMode {
                    case .list:
                        appsList(manager: manager)
                    case .grid:
                        appsGrid(manager: manager)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .top) {
            if let manager = appsManager, manager.isShowingStaleData, !manager.apps.isEmpty {
                StaleDataBanner(lastUpdated: manager.lastUpdated) {
                    await manager.loadApps()
                }
            }
        }
        .animation(.smooth, value: appsManager?.isShowingStaleData == true)
        .searchable(text: $searchText, prompt: Text("Apps.SearchPrompt"))
        .animation(.smooth.speed(2.0), value: searchText)
        .navigationTitle("Apps.Title")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Group {
                    if appsManager?.isRefreshing == true {
                        ProgressView()
                    }
                }
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItemGroup(placement: .topBarTrailing) {
                sortMenu
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarLeading) { AccountsButton() }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Apps.SortBy", selection: $sortOrder) {
                ForEach(AppSortOrder.allCases, id: \.self) { order in
                    Text(order.localizedName)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
    }

    private var moreMenu: some View {
        Menu {
            Picker("Apps.ViewAs", selection: $viewMode) {
                ForEach(AppsViewMode.allCases, id: \.self) { mode in
                    Label(mode.localizedName, systemImage: mode.systemImage)
                        .tag(mode)
                }
            }
            .pickerStyle(.inline)
            Divider()
            Button {
                openURL(URL(string: "https://github.com/katagaki/Symphony")!)
            } label: {
                Label("Shared.SourceCode", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private func appsList(manager: AppsManager) -> some View {
        List(filteredAndSortedApps) { app in
            NavigationLink(value: AppDestination.app(app)) {
                AppRowView(
                    app: app,
                    latestBuild: manager.latestBuildByApp[app.id],
                    forceRefreshIcons: forceRefreshIcons
                )
            }
            .matchedTransitionSource(id: app.id, in: namespace)
        }
        .listStyle(.plain)
        .refreshable {
            forceRefreshIcons = true
            await manager.loadApps()
            forceRefreshIcons = false
        }
    }

    private func appsGrid(manager: AppsManager) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 70), spacing: 16, alignment: .top)],
                spacing: 16
            ) {
                ForEach(filteredAndSortedApps) { app in
                    NavigationLink(value: AppDestination.app(app)) {
                        VStack(spacing: 8) {
                            AppIconView(app: app, forceRefresh: forceRefreshIcons)
                                .frame(width: 60, height: 60)
                                .overlay(alignment: .bottomTrailing) {
                                    if let latestBuild = manager.latestBuildByApp[app.id] {
                                        AppIconBuildBadge(build: latestBuild)
                                    }
                                }
                            Text(app.attributes.name)
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .matchedTransitionSource(id: app.id, in: namespace)
                }
            }
            .padding()
        }
        .refreshable {
            forceRefreshIcons = true
            await manager.loadApps()
            forceRefreshIcons = false
        }
    }
}
