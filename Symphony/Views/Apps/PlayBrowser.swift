import GoogleSignIn
import SwiftUI

struct PlayBrowser<Detail: View>: View {
    let authorization: PlayAuthorization?
    let locked: Bool
    @ViewBuilder let detail: (PlayApp) -> Detail
    let disconnect: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AuthenticationManager.self) private var authManager
    @AppStorage("confirmPlayEdit") private var confirmEdit = true
    @State private var selection: PlayApp?
    @State private var search = ""
    @State private var sort = AppSortOrder.name
    @AppStorage("playViewMode") private var mode = AppsViewMode.list
    @Namespace private var namespace

    private var apps: [PlayApp] {
        let source = authorization?.apps ?? DemoData.apps.map {
            PlayApp(packageName: $0.attributes.bundleId, displayName: $0.attributes.name)
        }
        let key: KeyPath<PlayApp, String> = sort == .name ? \.name : \.packageName
        return source.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) ||
            $0.packageName.localizedCaseInsensitiveContains(search)
        }.sorted { $0[keyPath: key].localizedCaseInsensitiveCompare($1[keyPath: key]) == .orderedAscending }
    }

    var body: some View {
        if sizeClass == .regular {
            NavigationSplitView {
                browser
            } detail: {
                if let selection {
                    NavigationStack { detail(selection).id(selection.id) }
                } else {
                    ContentUnavailableView("Apps.NoSelection", systemImage: "app.dashed")
                        .background(Color(uiColor: .systemGroupedBackground))
                }
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        } else {
            NavigationStack {
                browser
                    .navigationDestination(item: $selection) { app in
                        detail(app).navigationTransition(.zoom(sourceID: app.id, in: namespace))
                    }
            }
        }
    }

    private var browser: some View {
        Group {
            if let authorization, authorization.apps.isEmpty {
                if authorization.loading {
                    ProgressView("Apps.Loading")
                } else {
                    ContentUnavailableView {
                        Label("No accessible apps", systemImage: "app.dashed")
                    } description: {
                        if let error = authorization.error { Text(error) }
                    } actions: {
                        Button("Shared.Retry") { Task { await authorization.reload() } }
                    }
                }
            } else if apps.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if mode == .list {
                List {
                    ForEach(apps) { app in
                        Button { selection = app } label: {
                            HStack(spacing: 12) {
                                PlayAppIcon(app: app, demo: authorization == nil, size: 64)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(app.name).font(.headline)
                                    Text(app.packageName).font(.caption).foregroundStyle(.secondary)
                                    if authorization == nil {
                                        HStack(spacing: 4) {
                                            Image(systemName: "arrow.up.circle.fill").foregroundStyle(.green)
                                            Text(verbatim: "2.4.0 · 35%").foregroundStyle(.secondary)
                                        }
                                        .font(.caption)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selection == app ? Color.accentColor.opacity(0.15) : Color.clear)
                        .matchedTransitionSource(id: app.id, in: namespace)
                    }
                }
                .listStyle(.plain)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 16, alignment: .top)], spacing: 16) {
                        ForEach(apps) { app in
                            Button { selection = app } label: {
                                VStack(spacing: 8) {
                                    PlayAppIcon(app: app, demo: authorization == nil, size: 60)
                                    Text(app.name).font(.subheadline).lineLimit(1).truncationMode(.middle)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, sizeClass == .regular ? 8 : 0)
                                .background {
                                    if selection == app { RoundedRectangle(cornerRadius: 16).fill(.tint.opacity(0.2)) }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .matchedTransitionSource(id: app.id, in: namespace)
                        }
                    }
                    .padding()
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let authorization, !authorization.apps.isEmpty, let error = authorization.error {
                Text(error).font(.callout).foregroundStyle(.red).padding()
            }
        }
        .refreshable { if !locked { await authorization?.reload() } }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("App name or package name"))
        .navigationTitle("Apps.Title")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { sortMenu }
            ToolbarItem(placement: sizeClass == .compact ? .topBarLeading : .topBarTrailing) {
                Menu {
                    if let authorization {
                        Text(authorization.user?.profile?.email ?? "Google Play")
                        Toggle("Confirm Before Editing", isOn: $confirmEdit)
                        Button("Disconnect", role: .destructive, action: disconnect)
                            .disabled(locked)
                    } else {
                        Text("Demo Mode")
                        Button("Shared.ExitDemoMode") { authManager.signOut() }
                    }
                } label: { Image(systemName: "person.crop.circle") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Apps.ViewAs", selection: $mode) {
                        ForEach(AppsViewMode.allCases, id: \.self) { option in
                            Label(option.localizedName, systemImage: option.systemImage).tag(option)
                        }
                    }
                    .pickerStyle(.inline)
                } label: { Image(systemName: "ellipsis") }
            }
        }
        .disabled(locked)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Apps.SortBy", selection: $sort) {
                Text("Apps.Sort.Name").tag(AppSortOrder.name)
                Text("Package name").tag(AppSortOrder.bundleId)
            }
        } label: { Image(systemName: "arrow.up.arrow.down") }
    }
}

struct PlayAppIcon: View {
    let app: PlayApp
    let demo: Bool
    let size: CGFloat

    var body: some View {
        Group {
            if demo, let name = DemoData.iconNames[app.packageName] {
                Image(decorative: name.replacingOccurrences(of: "App.", with: "Play.")).resizable()
            } else if !demo, let image = PlayIcons.shared.images[app.packageName] {
                Image(uiImage: image).resizable()
            } else {
                Text(String(app.name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.45, weight: .bold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.2, style: .circular))
        .task(id: app.packageName) {
            if !demo { await PlayIcons.shared.load(app.packageName) }
        }
    }
}

struct PlayAppHeader: View {
    let app: PlayApp
    let demo: Bool

    var body: some View {
        Section {
            VStack(spacing: 8) {
                PlayAppIcon(app: app, demo: demo, size: 128)
                VStack(spacing: 4) {
                    Text(app.name).font(.title2.bold())
                    Text(app.packageName).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .listRowBackground(Color.clear)
        }
        .listSectionSpacing(0)
    }
}
