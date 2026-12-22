import SwiftUI

struct CatalogRootView: View {
    @State private var catalog: Catalog?
    @State private var loadError: String?
    @State private var isLoading = false

    var body: some View {
        Group {
            if let catalog {
                CatalogTabsView(catalog: catalog)
            } else if isLoading {
                ProgressView("Loading equipment catalog")
            } else {
                ContentUnavailableView {
                    Label("Catalog unavailable", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(loadError ?? "The bundled equipment catalog could not be loaded.")
                } actions: {
                    Button("Try Again", action: loadCatalog)
                }
            }
        }
        .task {
            loadCatalog()
        }
    }

    private func loadCatalog() {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        Task {
            do {
                let loadedCatalog = try await Task.detached(priority: .userInitiated) {
                    try Catalog.load()
                }.value
                catalog = loadedCatalog
#if DEBUG
                StoreScreenshot.report("ready")
#endif
            } catch {
                loadError = error.localizedDescription
#if DEBUG
                StoreScreenshot.report(error.localizedDescription)
#endif
            }
            isLoading = false
        }
    }
}

private struct CatalogTabsView: View {
    let catalog: Catalog
    @State private var selectedTab = "land"

    init(catalog: Catalog) {
        self.catalog = catalog
#if DEBUG
        if let screen = StoreScreenshot.screen {
            _selectedTab = State(initialValue: screen.hasPrefix("cards") ? "cards" : screen)
        }
#endif
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(EquipmentDomain.allCases) { domain in
                NavigationStack {
                    CatalogBrowseView(catalog: catalog, domain: domain)
                }
                .tabItem {
                    Label(domain.title, image: domain.iconName)
                }
                .tag(domain.rawValue)
            }
            NavigationStack {
                StudySetupView(catalog: catalog)
            }
            .tabItem {
                Label("Cards", systemImage: "rectangle.stack")
            }
            .tag("cards")
        }
    }
}

private extension EquipmentDomain {
    var iconName: String {
        switch self {
        case .land: "ic_land"
        case .air: "ic_air"
        case .sea: "ic_sea"
        }
    }
}

private struct CatalogBrowseView: View {
    let catalog: Catalog
    let domain: EquipmentDomain
    @State private var query = ""
    @State private var selectedEntry: CatalogEntry?
    @FocusState private var searchFocused: Bool

    private var results: [CatalogEntry] {
        catalog.entries(for: domain).filter { $0.matches(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search equipment", text: $query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit {
                        WEGAnalytics.search(query: query, resultCount: results.count)
                        searchFocused = false
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            .padding([.horizontal, .top])

            ScrollView {
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .padding(.top, 48)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                        ForEach(results) { entry in
                            Button {
                                searchFocused = false
                                selectedEntry = entry
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    LocalAssetImage(url: imageURL(for: entry), fit: false)
                                        .frame(height: 110)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(entry.name)
                                        .font(.subheadline)
                                        .lineLimit(3)
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(8)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $selectedEntry) { entry in
            NavigationStack {
                EquipmentDetailView(catalog: catalog, entry: entry)
            }
        }
        .onAppear {
            WEGAnalytics.viewItemList(category: domain.title)
        }
    }

    private func imageURL(for entry: CatalogEntry) -> URL? {
        try? catalog.assetURL(for: entry.imagePath)
    }
}

private struct EquipmentDetailView: View {
    let catalog: Catalog
    let entry: CatalogEntry
    @Environment(\.dismiss) private var dismiss
    @State private var detail: CatalogDetail?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let detail {
                detailContent(detail)
            } else if let loadError {
                ContentUnavailableView("Equipment unavailable", systemImage: "exclamationmark.triangle", description: Text(loadError))
            } else {
                ProgressView("Loading equipment")
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close", systemImage: "xmark") {
                    dismiss()
                }
            }
        }
        .task(id: entry.id) {
            do {
                let loadedDetail = try await Task.detached(priority: .userInitiated) {
                    try catalog.loadDetail(for: entry)
                }.value
                detail = loadedDetail
                WEGAnalytics.viewItem(name: entry.name, category: entry.domain.title)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func detailContent(_ detail: CatalogDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if detail.photos.isEmpty {
                    LocalAssetImage(url: imageURL(for: entry), fit: true)
                        .frame(height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    TabView {
                        ForEach(Array(detail.photos.enumerated()), id: \.offset) { photo in
                            LocalAssetImage(url: try? catalog.assetURL(for: photo.element), fit: true)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .padding(.horizontal, 2)
                        }
                    }
                    .tabViewStyle(.page)
                    .frame(height: 300)
                }

                Text(detail.title)
                    .font(.title2.bold())
                Text(detail.description.isEmpty ? detail.title : detail.description)
                    .font(.body)

                factRow("Role", detail.role)
                if !detail.origin.isEmpty { factRow("Origin", detail.origin) }
                if !detail.introduced.isEmpty { factRow("Introduced", detail.introduced) }
                if !detail.proliferation.isEmpty { factRow("Proliferation", detail.proliferation) }

                ForEach(detail.sections) { section in
                    SpecSectionView(section: section)
                }
            }
            .padding()
        }
    }

    private func imageURL(for entry: CatalogEntry) -> URL? {
        try? catalog.assetURL(for: entry.imagePath)
    }

    private func factRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(label).fontWeight(.semibold)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}

private struct SpecSectionView: View {
    let section: SpecSection

    var body: some View {
        DisclosureGroup(section.name) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(section.facts.enumerated()), id: \.offset) { _, fact in
                    HStack(alignment: .top, spacing: 12) {
                        Text(fact.label).fontWeight(.medium)
                        Spacer(minLength: 8)
                        Text(fact.value).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 6)
                    Divider()
                }
                ForEach(section.sections) { child in
                    SpecSectionView(section: child)
                }
            }
            .padding(.top, 8)
        }
        .font(.headline)
    }
}

#if DEBUG
enum StoreScreenshot {
    static var screen: String? {
        ProcessInfo.processInfo.environment["WEG_SCREENSHOT_SCREEN"]
    }

    static func report(_ message: String) {
        guard screen != nil else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("weg-screenshot-status.txt")
        do {
            try message.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSLog("Could not write screenshot status: %@", error.localizedDescription)
        }
    }
}

struct CatalogPreview<Content: View>: View {
    @State private var result: Result<Catalog, Error>?
    @ViewBuilder let content: (Catalog) -> Content

    var body: some View {
        Group {
            if let result {
                switch result {
                case .success(let catalog):
                    content(catalog)
                case .failure(let error):
                    ContentUnavailableView(
                        "Catalog unavailable",
                        systemImage: "exclamationmark.triangle",
                        description: Text(error.localizedDescription)
                    )
                }
            } else {
                ProgressView("Loading equipment catalog")
            }
        }
        .task {
            do {
                let catalog = try await Task.detached(priority: .userInitiated) {
                    try Catalog.load()
                }.value
                result = .success(catalog)
            } catch {
                result = .failure(error)
            }
        }
    }
}

#Preview("Catalog") {
    CatalogRootView()
}

#Preview("Equipment detail") {
    CatalogPreview { catalog in
        if let entry = catalog.entries.first {
            NavigationStack {
                EquipmentDetailView(catalog: catalog, entry: entry)
            }
        } else {
            ContentUnavailableView("No equipment", systemImage: "shippingbox")
        }
    }
}
#endif
