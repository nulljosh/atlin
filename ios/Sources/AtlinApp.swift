import SwiftUI
import MapKit

@main
struct AtlinApp: App {
    @State private var store = Store()
    @State private var auth = Auth()

    // Photos stay on the device, so a home you scroll back to never loads twice.
    init() { URLCache.shared = URLCache(memoryCapacity: 64 << 20, diskCapacity: 256 << 20) }

    var body: some Scene {
        WindowGroup {
            BrowseView().environment(store).environment(auth)
            #if os(macOS)
                .frame(minWidth: 960, minHeight: 640)
            #endif
        }
        #if os(macOS)
        .windowStyle(.hiddenTitleBar)  // the map runs to the top edge; nothing sits above it
        .defaultSize(width: 1280, height: 800)
        #endif
    }
}

// One set of numbers for both platforms, the same ones the web uses: an 8 point grid, cards 28, grouped 20.
enum Space {
    static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 16, l: CGFloat = 24, xl: CGFloat = 32
    static let margin: CGFloat = 20, control: CGFloat = 48, card: CGFloat = 28, grouped: CGFloat = 20
}

enum Tab { case homes, saved, settings }

struct BrowseView: View {
    @Environment(Store.self) private var store
    @Environment(Auth.self) private var auth
    #if os(macOS)
    @State private var tab: Tab = UserDefaults.standard.bool(forKey: "openSaved") ? .saved : .homes
    @AppStorage("sidebar") private var sidebar = true
    #endif
    @State private var camera: MapCameraPosition = .automatic
    @State private var lonSpan = 0.22
    @State private var mapWidth: Double = 390
    // Where the app itself last moved the camera. A settle there is not a move the person made.
    @State private var expected: CLLocationCoordinate2D?
    @State private var lookup: Task<Void, Never>?
    @State private var note: String?

    // Same rule as the web map (src/lib/mapPins.js): cap the pins by zoom, then drop any
    // pill that would sit on top of one already placed.
    private var pins: [Listing] {
        let zoom = log2(360 / max(lonSpan, 0.0005))
        // The phone and Mac maps are bigger than the web's, so the caps are 3x; the overlap check does the thinning.
        let cap = zoom <= 11 ? 24 : zoom <= 12 ? 36 : zoom <= 13 ? 66 : zoom <= 14 ? 108 : Int.max
        let scale = 360 * mapWidth / max(lonSpan, 0.0005)  // points per world width
        var out: [Listing] = [], boxes: [CGRect] = []
        for l in store.visible {
            if out.count >= cap { break }
            let lat = max(-85, min(85, l.lat)) * .pi / 180
            let x = (l.lng + 180) / 360 * scale
            let y = (1 - log(tan(.pi / 4 + lat / 2)) / .pi) / 2 * scale
            // Native pills are bigger than the web's: ~10 points a character, 34 tall.
            let w = Double(l.priceText.count) * 10 + 28
            let box = CGRect(x: x - w / 2 - 4, y: y - 38, width: w + 8, height: 42)
            if boxes.contains(where: { $0.intersects(box) }) { continue }
            out.append(l); boxes.append(box)
        }
        return out
    }

    private var map: some View {
        Map(position: $camera) {
            ForEach(pins.filter { $0.id != store.viewing?.id }) { l in
                Annotation(l.priceText, coordinate: .init(latitude: l.lat, longitude: l.lng)) {
                    // A tap opens the home in the sheet, the same page the list opens.
                    Button { store.opened = l } label: { PricePill(text: l.priceText).padding(8).contentShape(Rectangle()) }.buttonStyle(.plain)
                        .accessibilityLabel([l.priceText, l.statsText, l.address ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                }
                .annotationTitles(.hidden)
            }
            if let v = store.viewing {
                Annotation(v.priceText, coordinate: .init(latitude: v.lat, longitude: v.lng)) {
                    PricePill(text: v.priceText, selected: true).accessibilityLabel("\(v.priceText), open now")
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { cameraSettled($0.region) }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { mapWidth = $0 }
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            VStack(alignment: .trailing, spacing: Space.s) {
                Button(action: locate) {
                    Image(systemName: "location.fill").accessibilityLabel("Current location")
                        .font(.body.weight(.semibold))
                        .frame(width: Space.control, height: Space.control)
                        .glassPill()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Current location")
                .help("Go to where you are")
                if let note {
                    Text(note)
                        .font(.footnote)
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, Space.m)
                        .padding(.vertical, Space.s)
                        .frame(maxWidth: 260, alignment: .trailing)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Space.grouped))
                }
            }
            .padding(Space.m)
            #if os(macOS)
            .ignoresSafeArea()
            #endif
        }
    }

    var body: some View {
        content
            .onChange(of: auth.user) { _, u in
                // Signing in merges this device's saved homes with the account's, both ways.
                guard u != nil else { return }
                let mine = Set(store.saved.map(\.id)), theirs = Set(auth.favorites)
                for l in store.listings where theirs.contains(l.id) && !mine.contains(l.id) { store.saved.append(l) }
                Task { await auth.saveFavorites(Array(mine.union(theirs))) }
            }
            .task {
                guard store.needsLocate else { return }
                store.needsLocate = false
                if let here = await Locator().current() { store.place = here }
            }
            .task(id: "\(store.place.id)-\(store.mode)") {
                // A town reached by panning adds its homes and leaves the camera where the person put it.
                if store.fromMap {
                    store.fromMap = false
                    await store.load(merge: true)
                    return
                }
                store.listings = []
                // Frame the place itself: a neighbourhood fills the map, a big city stops at 0.22 degrees.
                let b = store.place.bounds
                let tall = min(max(b.map { $0.n - $0.s } ?? 0.22, 0.03), 0.22), wide = min(max(b.map { $0.e - $0.w } ?? 0.22, 0.03), 0.22)
                // On iPhone the list sheet covers the bottom half, so aim a little south of the town.
                #if os(iOS)
                let lift = tall * 0.18
                #else
                let lift = 0.0
                #endif
                let target = CLLocationCoordinate2D(latitude: store.place.lat - lift, longitude: store.place.lng)
                expected = target
                camera = .region(.init(center: target, span: .init(latitudeDelta: tall, longitudeDelta: wide)))
                await store.load()
            }
    }

    // Every settled camera sets the list to the screen. Only a move the person made may look up a new town.
    private func cameraSettled(_ r: MKCoordinateRegion) {
        lonSpan = r.span.longitudeDelta
        let h = r.span.latitudeDelta / 2, w = r.span.longitudeDelta / 2
        store.view = Bounds(s: r.center.latitude - h, n: r.center.latitude + h, w: r.center.longitude - w, e: r.center.longitude + w)
        let byApp = expected.map { abs($0.latitude - r.center.latitude) < 0.002 && abs($0.longitude - r.center.longitude) < 0.002 } ?? false
        expected = nil
        if !byApp { personMoved(to: r.center, lonSpan: r.span.longitudeDelta) }
    }

    // Nominatim allows one request a second, so wait a second after the move before asking.
    private func personMoved(to c: CLLocationCoordinate2D, lonSpan span: Double) {
        lookup?.cancel()
        // Zoomed out past zoom 10 or still inside the town: nothing to load (same rules as Listings.jsx).
        guard span <= 360.0 / 1024 else { return }
        if let b = store.place.bounds, b.contains(c.latitude, c.longitude) { return }
        lookup = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            guard let next = await store.reverse(lat: c.latitude, lng: c.longitude),
                  next.name != store.place.name || next.countryCode != store.place.countryCode else { return }
            store.fromMap = true
            store.place = next
        }
    }

    // The round location button: one fix, then the camera goes there and the town under it loads.
    private func locate() {
        Task { @MainActor in
            let locator = Locator()
            guard let loc = await locator.fix() else {
                note = locator.denied ? "Location is off for Atlin. Turn it on in Settings to find homes near you." : "Could not find your location."
                return
            }
            note = nil
            let c = loc.coordinate
            let span = 360.0 / 8192
            expected = c
            camera = .region(.init(center: c, span: .init(latitudeDelta: span, longitudeDelta: span)))
            personMoved(to: c, lonSpan: span)
        }
    }

    #if os(iOS)
    // The map fills the screen. Listings live in a glass sheet that rides over it,
    // the way Maps does it: drag it down for the map, up for the list.
    @State private var sheet = true
    // QA and screenshots: `-detent large` opens the list expanded.
    @State private var detent: PresentationDetent = UserDefaults.standard.string(forKey: "detent") == "large" ? .large : .fraction(0.45)

    private var content: some View {
        map.sheet(isPresented: $sheet) {
            ListingSheet(detent: $detent)
                .presentationDetents([.height(168), .fraction(0.45), .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                .presentationCornerRadius(Space.card)
                .interactiveDismissDisabled()
                .glassSheetBackground()
        }
    }
    #else
    // The Mac: one nav across the bottom of the window, and the page it picks above it.
    // Home is the map, with a list beside it that can be hidden. The map stays alive under the other pages.
    private var content: some View {
        VStack(spacing: 0) {
            ZStack {
                home.accessibilityHidden(tab != .homes)
                if tab == .saved {
                    NavigationStack {
                        SavedView().navigationDestination(for: Listing.self) { ListingDetail(listing: $0).id($0.id) }
                    }
                    .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                }
                if tab == .settings {
                    SettingsView { tab = .homes }
                        .frame(maxWidth: 640).frame(maxWidth: .infinity)
                        .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
                }
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 0) {
                navButton("Home", "house", .homes)
                navButton("Saved", "heart", .saved)
                navButton("Profile", "person.crop.circle", .settings)
            }
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .onChange(of: store.opened) { _, l in if l != nil { sidebar = true } }  // a price tapped on the map opens beside it
    }

    private var home: some View {
        HStack(spacing: 0) {
            if sidebar {
                HomesView(detent: .constant(.large))
                    .frame(width: 360)
                    .background(.regularMaterial)
            }
            map.overlay(alignment: .topLeading) {
                HStack(alignment: .top, spacing: Space.s) {
                    Button { sidebar.toggle() } label: {
                        Image(systemName: "sidebar.left").font(.body.weight(.semibold))
                            .frame(width: Space.control, height: Space.control)
                            .contentShape(Circle())
                            .glassPill()
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .help(sidebar ? "Hide the list" : "Show the list")
                    .accessibilityLabel(sidebar ? "Hide the list" : "Show the list")
                    PlaceField()
                    if store.saleAvailable { ModePill() }
                }
                .padding(Space.m)
                .padding(.leading, sidebar ? 0 : 72)  // clear of the window buttons
                .padding(.trailing, 72)  // room for the location button
                .ignoresSafeArea()
            }
        }
    }

    private func navButton(_ title: LocalizedStringKey, _ icon: String, _ t: Tab) -> some View {
        Button { tab = t } label: {
            VStack(spacing: Space.xs) {
                Image(systemName: icon).symbolVariant(tab == t ? .fill : .none).font(.title3)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(width: 144).frame(minHeight: 48)
            .foregroundStyle(tab == t ? Color.accentColor : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tab == t ? .isSelected : [])
    }
    #endif
}

extension View {
    // iOS 26 sheets are Liquid Glass at partial heights on their own; earlier
    // systems get the thin material so the map still shows through.
    @ViewBuilder func glassSheetBackground() -> some View {
        #if os(iOS)
        if #available(iOS 26, *) { self } else { presentationBackground(.ultraThinMaterial) }
        #else
        self
        #endif
    }

    @ViewBuilder func glassPill() -> some View {
        if #available(iOS 26, macOS 26, *) { glassEffect(.regular, in: Capsule()) } else { background(.ultraThinMaterial, in: Capsule()) }
    }
}

#if os(iOS)
/// Home, Saved and Profile. The tab bar sits inside the sheet, so it stays at the bottom of the screen at every height.
struct ListingSheet: View {
    @Environment(Store.self) private var store
    @State private var tab: Tab = UserDefaults.standard.bool(forKey: "openSaved") ? .saved : .homes  // `-openSaved YES`, for tests
    @Binding var detent: PresentationDetent

    private var saved: some View {
        NavigationStack {
            SavedView().navigationDestination(for: Listing.self) { ListingDetail(listing: $0).id($0.id) }
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            HomesView(detent: $detent)
                .tabItem { Label("Home", systemImage: "house") }.tag(Tab.homes)
            saved.tabItem { Label("Saved", systemImage: "heart") }.tag(Tab.saved)
            SettingsView { tab = .homes }
                .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(Tab.settings)
        }
    }

    var body: some View {
        tabs
        .onChange(of: tab) { _, t in if t != .homes { detent = .large } }  // both need the room
        .onChange(of: store.opened) { _, l in if l != nil { tab = .homes } }  // a price tapped on the map
    }
}
#endif

/// Every home on the map, with the town search and the filters.
struct HomesView: View {
    @Environment(Store.self) private var store
    @Environment(Auth.self) private var auth
    @Binding var detent: PresentationDetent
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var path: [Listing] = []

    var body: some View {
        @Bindable var store = store
        NavigationStack(path: $path) {
            Group {
                if store.loading && store.listings.isEmpty {
                    VStack(spacing: Space.m) {
                        ProgressView()
                        Text("Pulling live listings for \(store.place.name)").font(.footnote).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if store.listings.isEmpty {
                    ContentUnavailableView {
                        Label(store.failed ? "Could not load listings" : "No listings here yet", systemImage: store.failed ? "wifi.slash" : "house")
                    } description: {
                        Text(store.failed ? "Check your connection." : "Atlin only shows real listings. Try a bigger town nearby.")
                    } actions: {
                        if store.failed { Button("Try again") { Task { await store.load() } }.buttonStyle(.borderedProminent) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Space.l) {
                            #if os(macOS)
                            Text("Homes \(store.mode == "sale" ? "for sale" : "for rent") in \(store.place.name)")
                                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                            #endif
                            FilterRow()
                            HStack {
                                Text("\(store.visible.count) listings").font(.footnote).foregroundStyle(.secondary)
                                #if os(macOS)
                                Spacer()
                                if auth.user != nil { saveSearch }
                                #endif
                            }
                            if store.visible.isEmpty {
                                ContentUnavailableView {
                                    Label("Nothing matches", systemImage: "line.3.horizontal.decrease")
                                } description: {
                                    Text("Loosen a filter or move the map.")
                                } actions: {
                                    if store.filtered { Button("Clear filters") { store.clearFilters() }.buttonStyle(.borderedProminent) }
                                }
                            }
                            ForEach(store.visible) { l in
                                NavigationLink(value: l) { ListingCard(listing: l) }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Space.margin)
                        .padding(.vertical, Space.m)
                    }
                }
            }
            .onChange(of: store.listings.count) { _, n in
                // `-openFirst 1` jumps to the top listing, for screenshots.
                if n > 0, path.isEmpty, UserDefaults.standard.bool(forKey: "openFirst"), let first = store.visible.first(where: { !$0.photos.isEmpty }) ?? store.visible.first { path = [first] }
            }
            .onChange(of: store.opened, initial: true) { _, l in  // initial: this tab may be created by the tap
                guard let l else { return }
                path = [l]; detent = .large; store.opened = nil
            }
            .refreshable { await store.load() }
            .navigationTitle(store.place.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: Listing.self) { ListingDetail(listing: $0).id($0.id) }
            #if os(iOS)
            .toolbar {
                if auth.user != nil { ToolbarItem(placement: .primaryAction) { saveSearch } }
                if store.saleAvailable {
                    ToolbarItem(placement: .primaryAction) {
                        Picker("Mode", selection: $store.mode) {
                            Text("Rent").tag("rent")
                            Text("Buy").tag("sale")
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search any town")
            .searchSuggestions {
                ForEach(results) { p in
                    Button { choose(p) } label: {
                        VStack(alignment: .leading) {
                            Text(p.name)
                            Text(p.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            // Return takes the top match, so typing a town and pressing Return just works.
            .onSubmit(of: .search) {
                Task {
                    let list = results.isEmpty ? await store.search(query) : results
                    if let p = list.first { choose(p) }
                }
            }
            .task(id: query) {
                guard query.count > 1 else { results = []; return }
                // Nominatim allows one request a second, so wait for a pause in typing.
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                results = await store.search(query)
            }
            #endif
        }
    }

    private var saveSearch: some View {
        let saved = auth.searches.contains { ($0["id"] as? String) == store.searchID }
        return Button {
            var list = auth.searches.filter { ($0["id"] as? String) != store.searchID }
            if !saved { list.insert(store.currentSearch(), at: 0) }
            Task { await auth.saveSearches(Array(list.prefix(12))) }
        } label: { Image(systemName: saved ? "bookmark.fill" : "bookmark") }
        .help(saved ? "Remove saved search" : "Save search")
        .accessibilityLabel(saved ? "Remove saved search" : "Save search")
    }

    private func choose(_ p: Place) {
        store.place = p
        query = ""
        results = []
        detent = .fraction(0.45)
    }
}

// Beds, type, price and sort: one swipeable row of capsule menus, like the web filter bar.
struct FilterRow: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: Space.s) {
            #if os(macOS)
            // Mac: one line of small quick picks, then the filters in an even grid of three.
            HStack(spacing: Space.s) { modes }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 3), spacing: Space.s) { menus }
            #else
            row { modes }
            row { menus }
            #endif
        }
    }

    #if os(iOS)
    private func row<C: View>(@ViewBuilder _ chips: () -> C) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: Space.s) { chips() } }
    }
    #endif

    private var modes: some View {
        ForEach(DealMode.allCases) { m in
            Button { store.apply(m) } label: {
                #if os(macOS)
                Text(m == .value ? "Best value" : m.rawValue).font(.caption.weight(.medium)).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(store.isActive(m) ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.quaternary), in: Capsule())
                    .foregroundStyle(store.isActive(m) ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                #else
                Text(m.rawValue).font(.subheadline.weight(.medium))
                    .padding(.horizontal, Space.m).frame(minHeight: 44)
                    .background(store.isActive(m) ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.quaternary), in: Capsule())
                    .foregroundStyle(store.isActive(m) ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                #endif
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(store.isActive(m) ? .isSelected : [])
        }
    }

    @ViewBuilder private var menus: some View {
        @Bindable var store = store
                FilterMenu(title: "Beds", value: store.minBeds == 0 ? "Any" : "\(store.minBeds)+", active: store.minBeds > 0) {
                    Picker("Beds", selection: $store.minBeds) {
                        Text("Any beds").tag(0)
                        ForEach(1...4, id: \.self) { Text("\($0)+ beds").tag($0) }
                    }
                }
                FilterMenu(title: "Baths", value: store.minBaths == 0 ? "Any" : "\(store.minBaths.formatted())+", active: store.minBaths > 0) {
                    Picker("Baths", selection: $store.minBaths) {
                        Text("Any baths").tag(0.0)
                        ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { Text("\($0.formatted())+ baths").tag($0) }
                    }
                }
                FilterMenu(title: "Size", value: store.minSqft == 0 ? "Any" : store.sizeLabel(store.minSqft), active: store.minSqft > 0) {
                    Picker("Size", selection: $store.minSqft) {
                        Text("Any size").tag(0.0)
                        ForEach(store.sizeSteps, id: \.self) { Text(store.sizeLabel($0)).tag($0) }
                    }
                }
                FilterMenu(title: "Type", value: store.type.map { $0 == "condo" ? "Apartment" : $0.capitalized } ?? "All", active: store.type != nil) {
                    Picker("Type", selection: $store.type) {
                        Text("All types").tag(String?.none)
                        Text("House").tag(String?.some("house"))
                        Text("Apartment").tag(String?.some("condo"))
                        Text("Townhouse").tag(String?.some("townhouse"))
                    }
                }
                FilterMenu(title: "Price", value: store.maxPrice.map { "Under \($0.formatted(.number.notation(.compactName)))" } ?? "Any", active: store.maxPrice != nil) {
                    Picker("Price", selection: $store.maxPrice) {
                        Text("Any price").tag(Double?.none)
                        ForEach(store.priceSteps, id: \.self) { Text("Under \($0.formatted(.number.notation(.compactName)))").tag(Double?.some($0)) }
                    }
                }
                FilterMenu(title: "Sort", value: store.sort.rawValue, active: store.sort != .deal) {
                    Picker("Sort", selection: $store.sort) {
                        ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
    }
}

#if os(macOS)
/// Rent or Buy, beside the search: it changes the pins and the list together.
struct ModePill: View {
    @Environment(Store.self) private var store

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach([("rent", "Rent"), ("sale", "Buy")], id: \.0) { tag, name in
                Button { store.mode = tag } label: {
                    Text(name).font(.subheadline.weight(.semibold))
                        .frame(width: 56, height: 40)
                        .foregroundStyle(store.mode == tag ? .white : .primary)
                        .background(store.mode == tag ? Color.accentColor : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(store.mode == tag ? .isSelected : [])
            }
        }
        .padding(Space.xs)
        .glassPill()
    }
}

/// The town search, floating on the map. Return takes the top match; Command F focuses it.
struct PlaceField: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    @State private var results: [Place] = []
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search any town", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit {
                        Task {
                            let list = results.isEmpty ? await store.search(query) : results
                            if let p = list.first { choose(p) }
                        }
                    }
                    .onExitCommand { query = ""; focused = false }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, Space.m)
            .frame(height: Space.control)
            .glassPill()
            if !results.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { p in
                        Button { choose(p) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(p.name)
                                Text(p.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.m).padding(.vertical, Space.s)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, Space.s)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Space.grouped, style: .continuous))
            }
        }
        .frame(minWidth: 200, maxWidth: 320)
        .background { Button("Search") { focused = true }.keyboardShortcut("f").hidden() }
        .task(id: query) {
            guard query.count > 1 else { results = []; return }
            // Nominatim allows one request a second, so wait for a pause in typing.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            results = await store.search(query)
        }
    }

    private func choose(_ p: Place) {
        store.place = p
        query = ""
        results = []
        focused = false
    }
}
#endif

struct FilterMenu<Content: View>: View {
    let title: String
    let value: String
    let active: Bool
    @ViewBuilder var content: Content

    var body: some View {
        Menu { content } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption2).foregroundStyle(active ? Color.white.opacity(0.8) : .secondary)
                HStack(spacing: Space.xs) {
                    Text(value).font(.subheadline.weight(.medium))
                    Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                }
            }
            .padding(.horizontal, Space.m)
            #if os(macOS)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            #else
            .frame(minHeight: Space.control)
            #endif
            .background(active ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: Capsule())
            .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

struct PricePill: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, Space.s).padding(.vertical, 5)
            .background(selected ? Color.white : Color.accentColor, in: Capsule())
            .foregroundStyle(selected ? Color.accentColor : Color.white)
            .overlay { if selected { Capsule().strokeBorder(Color.accentColor, lineWidth: 2) } }
            .scaleEffect(selected ? 1.25 : 1)
    }
}

struct Photo: View {
    let url: String?
    var width = 640
    // No photo: a grey street map of where the home is, same as the web card.
    var at: (lat: Double, lng: Double)? = nil
    @Environment(\.colorScheme) private var scheme

    private var map: URL? {
        guard url == nil, let at else { return nil }
        let span = 0.009, h = width * 11 / 16
        let dLat = span * Double(h) / Double(width) * cos(at.lat * .pi / 180)
        let bbox = [at.lng - span / 2, at.lat - dLat / 2, at.lng + span / 2, at.lat + dLat / 2].map { String(format: "%.5f", $0) }.joined(separator: ",")
        return URL(string: "https://server.arcgisonline.com/arcgis/rest/services/World_Street_Map/MapServer/export?bbox=\(bbox)&bboxSR=4326&size=\(width),\(h)&imageSR=3857&format=jpg&f=image")
    }

    // Feed photos are full-size originals; wsrv.nl serves a resized WebP, same as the web app (thumb in src/lib/format.js).
    // Craigslist has small sizes of its own, and the resizer took 1 to 2 seconds over each new photo.
    private var resized: URL? {
        if let url, url.hasPrefix("https://images.craigslist.org/") {
            let size = width <= 320 ? "300x300" : width <= 640 ? "600x450" : "1200x900"
            return URL(string: url.replacing(/_\d+x\d+\.jpg$/, with: "_\(size).jpg"))
        }
        guard let url, url.hasPrefix("http"),
              let q = url.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "https://wsrv.nl/?url=\(q)&w=\(width)&h=\(width * 11 / 16)&fit=cover&output=webp&q=82")
    }

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .overlay { picture.allowsHitTesting(false) }
            .clipped()
    }

    private var picture: some View {
        AsyncImage(url: resized ?? map) { phase in
            if let image = phase.image, map != nil {
                image.resizable().scaledToFill()
                    .grayscale(1).colorInvert(scheme == .dark).contrast(0.9)
                    .overlay { Circle().fill(Color.accentColor).frame(width: 18, height: 18).overlay(Circle().stroke(.white, lineWidth: 3)).shadow(radius: 3) }
            } else if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary).overlay { Image(systemName: "house").foregroundStyle(.secondary) }
            }
        }
    }
}

private extension View {
    @ViewBuilder func colorInvert(_ on: Bool) -> some View { if on { colorInvert() } else { self } }
}

// The web card, on a phone: photo on top, price, stats, address.
struct ListingCard: View {
    let listing: Listing
    #if os(macOS)
    private static let photoShape = 2.2
    #else
    private static let photoShape = 16.0 / 11.0
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Photo(url: listing.photos.first, width: 1200, at: (listing.lat, listing.lng))
                .aspectRatio(Self.photoShape, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Space.grouped, style: .continuous))
            HStack(spacing: Space.s) {
                Text(listing.priceText).font(.title3.weight(.bold))
                if listing.deal >= 5 {
                    Text("\(listing.deal)% under typical")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
                        .background(.green.opacity(0.14), in: Capsule())
                        .foregroundStyle(.green)
                }
            }
            .padding(.horizontal, Space.xs)
            VStack(alignment: .leading, spacing: 2) {
                if let open = listing.upcomingOpenHouse {
                    Text("Open house \(open)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
                Text(listing.statsText).font(.subheadline).foregroundStyle(.secondary)
                Text(listing.address ?? listing.city ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, Space.xs)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ListingDetail: View {
    @Environment(Auth.self) private var auth
    @Environment(Store.self) private var store
    let listing: Listing
    #if os(macOS)
    @State private var shown = 0
    @Environment(\.dismiss) private var dismiss
    #endif

    // Same rule as the web: same mode and bedroom count, within 25% on price.
    private var similar: [Listing] {
        Array(store.listings.filter {
            $0.id != listing.id && $0.mode == listing.mode && floor($0.beds) == floor(listing.beds) && abs($0.price - listing.price) <= listing.price * 0.25
        }.prefix(4))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                #if os(iOS)
                TabView {
                    ForEach(listing.photos.isEmpty ? [""] : listing.photos, id: \.self) { p in
                        Photo(url: p.isEmpty ? nil : p, width: 1200, at: (listing.lat, listing.lng)).frame(maxWidth: .infinity).clipped()
                    }
                }
                .tabViewStyle(.page)
                .frame(height: 280)
                #else
                Photo(url: listing.photos.indices.contains(shown) ? listing.photos[shown] : nil, width: 1200, at: (listing.lat, listing.lng))
                    .aspectRatio(16.0 / 9.0, contentMode: .fit).clipped()
                if listing.photos.count > 1 {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: Space.s) {
                            ForEach(listing.photos.indices, id: \.self) { i in
                                Button { shown = i } label: {
                                    Photo(url: listing.photos[i], width: 320)
                                        .frame(width: 72, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: Space.s))
                                        .opacity(i == shown ? 1 : 0.5)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Photo \(i + 1) of \(listing.photos.count)")
                                .accessibilityAddTraits(i == shown ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, Space.margin)
                    }
                    .frame(height: 48)
                }
                #endif

                VStack(alignment: .leading, spacing: Space.s) {
                    Text(listing.priceText).font(.largeTitle.bold())
                    if let was = listing.priceWas, was > listing.price {
                        Text("Dropped \((was - listing.price).formatted(.currency(code: listing.currency).precision(.fractionLength(0))))").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                    if let open = listing.upcomingOpenHouse {
                        Text("Open house \(open)").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                    }
                    if listing.deal >= 5 {
                        Text("\(listing.deal)% under typical for its size nearby").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    }
                    Text(listing.statsText).font(.title3).foregroundStyle(.secondary)
                    Text(listing.address ?? listing.city ?? "")
                    ForEach([listing.perAreaText, listing.mortgageText].compactMap { $0 }, id: \.self) {
                        Text($0).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let days = listing.listedDaysAgo {
                        Text(days == 0 ? "Listed today" : days == 1 ? "Listed yesterday" : "Listed \(days) days ago").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, Space.margin)

                if let h = listing.priceHistory, h.count > 1 {
                    PriceHistory(points: h, currency: listing.currency).padding(.horizontal, Space.margin)
                }
                WalkSection(lat: listing.lat, lng: listing.lng).padding(.horizontal, Space.margin)

                Map(initialPosition: .region(.init(center: .init(latitude: listing.lat, longitude: listing.lng),
                                                   span: .init(latitudeDelta: 0.02, longitudeDelta: 0.02)))) {
                    Marker(listing.priceText, coordinate: .init(latitude: listing.lat, longitude: listing.lng)).tint(Color.accentColor)
                }
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: Space.grouped, style: .continuous))
                .padding(.horizontal, Space.margin)
                .allowsHitTesting(false)

                if let link = listing.url.flatMap(URL.init) {
                    Link(destination: link) {
                        Text("View original listing").frame(maxWidth: .infinity, minHeight: Space.control)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .padding(.horizontal, Space.margin)
                }

                if !similar.isEmpty {
                    Text("Similar homes").font(.title2.weight(.semibold)).padding(.horizontal, Space.margin).padding(.top, Space.l)
                    LazyVStack(spacing: Space.l) {
                        ForEach(similar) { l in
                            NavigationLink(value: l) { ListingCard(listing: l) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Space.margin)
                }
            }
            .padding(.bottom, Space.l)
            #if os(macOS)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
            #endif
        }
        .task(id: listing.id) { store.viewing = listing }
        .onDisappear { if store.viewing?.id == listing.id { store.viewing = nil } }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { actions }
        #else
        .navigationBarBackButtonHidden(true)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: Space.s) {
                Button { dismiss() } label: { Label("Back", systemImage: "chevron.left") }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                actions
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            .padding(.horizontal, Space.margin).padding(.vertical, Space.s)
            .background(.bar)
        }
        #endif
    }

    @ViewBuilder private var actions: some View {
        if let link = listing.url.flatMap(URL.init) {
            ShareLink(item: link) { Image(systemName: "square.and.arrow.up").frame(width: 16, height: 16) }.accessibilityLabel("Share")
        }
        Button { store.toggle(listing); Task { await auth.saveFavorites(store.saved.map(\.id)) } } label: {
            Image(systemName: store.isSaved(listing) ? "heart.fill" : "heart").frame(width: 16, height: 16)
        }
        .accessibilityLabel(store.isSaved(listing) ? "Remove from saved" : "Save")
    }
}

struct SavedView: View {
    #if os(macOS)
    private static let columns = [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: Space.l, alignment: .top)]
    #else
    private static let columns = [GridItem(.flexible())]
    #endif
    @Environment(Store.self) private var store
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                #if os(macOS)
                Text("Saved homes").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                #endif
                SavedTools()
                if store.saved.isEmpty {
                    #if os(macOS)
                    ContentUnavailableView("Nothing saved", systemImage: "heart", description: Text("Click the heart on a home to keep it here."))
                        .frame(maxWidth: .infinity)
                    #else
                    ContentUnavailableView("Nothing saved", systemImage: "heart", description: Text("Tap the heart on a home to keep it here."))
                    #endif
                }
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Space.l) {
                    ForEach(store.saved) { l in
                        VStack(alignment: .leading, spacing: Space.s) {
                            NavigationLink { ListingDetail(listing: l) } label: { ListingCard(listing: l) }.buttonStyle(.plain)
                            PriceMove(listing: l)
                            NoteRow(id: l.id)
                        }
                    }
                }
            }
            .padding(Space.margin)
        }
        .proPlans($pro.showingPlans)
        .navigationTitle("Saved")
    }
}
