import SwiftUI

struct ServiceSidebar: View {
    let apps: AppsManager?
    @Binding var selection: SidebarItem?
    @Environment(AuthenticationManager.self) private var auth
    @Environment(PlayAuthorization.self) private var play
    @Environment(GitHubAccount.self) private var gitHub
    @State private var search = ""
    @State private var sort = AppSortOrder.name
    @State private var collapsed: Set<GroupID> = []
    @State private var collapsedResults: Set<GroupID> = []
    @State private var refreshing = false

    private enum GroupID: Hashable {
        case service(ServiceTab)
        case owner(String)
    }

    private var signedIn: Bool { auth.isAuthenticated || play.signedIn || gitHub.signedIn }
    private var visibleGitHubID: UUID? {
        collapsed.contains(.service(.actions)) ? nil : gitHub.selectedID
    }

    var body: some View {
        Group {
            if signedIn {
                sidebar
                    .searchable(text: $search, placement: .sidebar, prompt: "Apps and Repositories")
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } else {
                sidebar
            }
        }
        .navigationTitle("Forge")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { AccountsButton() }
            ToolbarItem(placement: .topBarTrailing) { options }
        }
        .onChange(of: search) { collapsedResults.removeAll() }
        .onChange(of: signedIn) { search = "" }
        .task(id: visibleGitHubID) {
            if visibleGitHubID != nil { await gitHub.reload() }
        }
    }

    private var sidebar: some View {
        let appleApps = sort.filtered(apps?.apps ?? [], matching: search)
        let playApps = sort.filtered(auth.isDemoMode ? DemoData.playApps : play.apps, matching: search)
        let owners = gitHub.sections(matching: search)
        let empty = appleApps.isEmpty && playApps.isEmpty && owners.isEmpty
        return List(selection: $selection) {
            if search.isEmpty || !appleApps.isEmpty {
                serviceSection(.appStore) { appleRows(appleApps) }
            }
            if search.isEmpty || !playApps.isEmpty {
                serviceSection(.googlePlay) { playRows(playApps) }
            }
            if search.isEmpty || !owners.isEmpty {
                serviceSection(.actions) { repositoryRows(owners) }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if empty && !search.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .refreshable { await refresh() }
    }

    private var options: some View {
        Menu {
            if auth.isAuthenticated || play.signedIn {
                Picker("Apps.SortBy", selection: $sort) {
                    ForEach(AppSortOrder.allCases, id: \.self) { order in
                        Text(order.localizedName).tag(order)
                    }
                }
                .pickerStyle(.inline)
            }
            if signedIn {
                Button("Refresh", systemImage: "arrow.clockwise") {
                    Task { await refresh() }
                }
                .disabled(refreshing)
            }
            Link(destination: URL(string: "https://github.com/katagaki/Symphony")!) {
                Label("Shared.SourceCode", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
    }

    private func serviceSection<Rows: View>(_ service: ServiceTab, @ViewBuilder rows: () -> Rows) -> some View {
        Section(isExpanded: expanded(.service(service))) {
            rows()
        } header: {
            ServiceLabel(service: service)
        }
    }

    private func expanded(_ id: GroupID) -> Binding<Bool> {
        let groups = search.isEmpty ? $collapsed : $collapsedResults
        return Binding {
            !groups.wrappedValue.contains(id)
        } set: { expanded in
            if expanded {
                groups.wrappedValue.remove(id)
            } else {
                groups.wrappedValue.insert(id)
            }
        }
    }

    private func signIn(_ service: ServiceTab) -> some View {
        SignInLink(service: service)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(.tint)
    }

    @ViewBuilder private func appleRows(_ results: [CiApp]) -> some View {
        if !auth.isAuthenticated {
            signIn(.appStore)
        } else if let apps {
            if apps.isShowingStaleData {
                StaleDataBanner(lastUpdated: apps.lastUpdated) { await apps.loadApps() }
            }
            if apps.isLoading && apps.apps.isEmpty {
                ProgressView("Apps.Loading")
            } else if apps.apps.isEmpty {
                if let error = apps.error {
                    Text(error).foregroundStyle(.red)
                    Button("Shared.Retry") { Task { await apps.loadApps() } }
                } else {
                    Text("Apps.NoApps").foregroundStyle(.secondary)
                }
            }
            ForEach(results) { app in
                NavigationLink(value: SidebarItem.app(app)) {
                    HStack(spacing: 10) {
                        AppIconView(app: app, forceRefresh: refreshing)
                            .frame(width: 30, height: 30)
                        Text(app.attributes.name).lineLimit(1)
                        if let build = apps.latestBuildByApp[app.id] {
                            Spacer(minLength: 0)
                            buildStatus(build)
                        }
                    }
                }
            }
        } else {
            ProgressView("Apps.Loading")
        }
    }

    private func buildStatus(_ build: CiBuildRun) -> some View {
        let progress = build.attributes.executionProgress
        let status = build.attributes.completionStatus
        return HStack(spacing: 5) {
            if let number = build.attributes.number {
                Text(verbatim: "#\(number)").font(.caption).foregroundStyle(.secondary)
            }
            BuildStatusSymbol(progress: progress, status: status, size: 15)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(BuildStatusBadge(progress: progress, status: status).labelText)
    }

    @ViewBuilder private func playRows(_ results: [PlayApp]) -> some View {
        if !auth.isDemoMode && play.loading && play.apps.isEmpty {
            ProgressView("Apps.Loading")
        } else if !auth.isDemoMode && !play.signedIn {
            signIn(.googlePlay)
        } else {
            if !auth.isDemoMode, let error = play.error { Text(error).foregroundStyle(.red) }
            if results.isEmpty {
                Text("No accessible apps").foregroundStyle(.secondary)
                Button("Shared.Retry") { Task { await play.reload() } }
            }
            ForEach(results) { app in
                NavigationLink(value: SidebarItem.play(app)) {
                    HStack(spacing: 10) {
                        PlayAppIcon(app: app, demo: auth.isDemoMode, size: 30)
                        Text(app.name).lineLimit(1)
                    }
                }
            }
        }
    }

    @ViewBuilder private func repositoryRows(_ owners: [(owner: String, repositories: [String])]) -> some View {
        if gitHub.restoring || (gitHub.loading && gitHub.repositories.isEmpty) {
            ProgressView()
        } else if !gitHub.signedIn {
            signIn(.actions)
        } else {
            RepositoryListStatus()
            ForEach(owners, id: \.owner) { section in
                DisclosureGroup(isExpanded: expanded(.owner(section.owner))) {
                    ForEach(section.repositories, id: \.self) { repository in
                        NavigationLink(value: SidebarItem.repository(repository)) {
                            Label {
                                Text(repository.split(separator: "/").last.map(String.init) ?? repository)
                                    .lineLimit(1)
                            } icon: {
                                Image(systemName: "book.closed")
                            }
                        }
                    }
                } label: {
                    if section.owner == gitHub.login {
                        Label("Personal", systemImage: "person")
                    } else {
                        Label { Text(verbatim: section.owner) } icon: { Image(systemName: "building.2") }
                    }
                }
            }
        }
    }

    private func refresh() async {
        guard signedIn, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        async let apple: Void? = apps?.loadApps()
        if !auth.isDemoMode {
            async let android: Void = play.reload()
            await gitHub.reload()
            await android
        }
        _ = await apple
    }
}
