import SwiftUI

extension ProPlan {
    static let app = ProPlan(
        name: "Atlin Pro", base: "com.nulljosh.brick.pro", firstVersion: "1.1.0", firstBuild: "100",
        symbol: "house.fill",
        points: [("Private notes on the homes you save", "note.text"),
                 ("Compare saved homes side by side", "rectangle.split.3x1"),
                 ("See how a price moved since you saved it", "chart.line.downtrend.xyaxis")],
        alwaysFree: "Searching, the map, every filter, deal scores, price history and saving homes stay free.",
        privacy: URL(string: "https://atlin.jaybulb.com/privacy.html")!)
}

/// Under a saved home: its private note. Free users get the button, which opens the plans.
struct NoteRow: View {
    let id: String
    @Environment(Store.self) private var store
    @ObservedObject private var pro = ProStore.shared
    @State private var writing = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if pro.isPro, writing || store.notes[id] != nil {
                TextField("Your note", text: Binding(get: { store.notes[id] ?? "" }, set: { store.notes[id] = $0.isEmpty ? nil : $0 }), axis: .vertical)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .padding(Space.m)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Space.grouped, style: .continuous))
            } else {
                Button { Task { if await pro.allows() { writing = true; focused = true } } } label: {
                    Label("Add a private note", systemImage: pro.isPro ? "note.text" : "lock")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, Space.xs)
    }
}

/// "Down $150 since you saved it", once the app has seen the home again at another price.
struct PriceMove: View {
    let listing: Listing
    @Environment(Store.self) private var store
    @ObservedObject private var pro = ProStore.shared

    var body: some View {
        if pro.isPro, let text = listing.moved(to: store.latest[listing.id]) {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor).padding(.horizontal, Space.xs)
        }
    }
}

extension Listing {
    func moved(to now: Double?) -> String? {
        guard let now, now != price else { return nil }
        let gap = abs(now - price).formatted(.currency(code: currency).precision(.fractionLength(0)))
        return "\(now < price ? "Down" : "Up") \(gap) since you saved it"
    }
}

/// At the top of Saved: compare, and Get Pro.
struct SavedTools: View {
    @Environment(Store.self) private var store
    @ObservedObject private var pro = ProStore.shared
    @State private var comparing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if store.saved.count > 1 {
                Button { Task { if await pro.allows() { comparing = true } } } label: {
                    Label("Compare side by side", systemImage: pro.isPro ? "rectangle.split.3x1" : "lock")
                        .font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: Space.control)
                        .background(.quaternary, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            if ProStore.canSell {
                VStack(alignment: .leading, spacing: Space.s) {
                    ProRow().buttonStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(Color.accentColor)
                    ProFooter().font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Space.grouped, style: .continuous))
            }
        }
        .navigationDestination(isPresented: $comparing) { CompareView() }
    }
}

/// Every saved home in its own column, one fact a row.
struct CompareView: View {
    @Environment(Store.self) private var store

    private var rows: [(String, (Listing) -> String?)] {
        [("Price", { $0.priceText }),
         ("Since saved", { $0.moved(to: store.latest[$0.id])?.replacingOccurrences(of: " since you saved it", with: "") }),
         ("Beds", { $0.beds > 0 ? $0.beds.formatted() : "Studio" }),
         ("Baths", { $0.baths > 0 ? $0.baths.formatted() : nil }),
         ("Size", { $0.areaText }),
         ("Price by size", { $0.perAreaText }),
         ("Deal", { $0.deal >= 5 ? "\($0.deal)% under typical" : nil }),
         ("Note", { store.notes[$0.id] })]
    }

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .topLeading, horizontalSpacing: Space.l, verticalSpacing: Space.m) {
                GridRow {
                    Text("")
                    ForEach(store.saved) { l in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Photo(url: l.photos.first, width: 480, at: (l.lat, l.lng))
                                .frame(width: 150, height: 103)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Text(l.address ?? l.city ?? "").font(.footnote).lineLimit(2).frame(width: 150, alignment: .leading)
                        }
                    }
                }
                ForEach(rows, id: \.0) { name, value in
                    Divider().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Text(name).font(.subheadline).foregroundStyle(.secondary)
                        ForEach(store.saved) { l in
                            Text(value(l) ?? "–").font(.subheadline.weight(.medium)).frame(width: 150, alignment: .leading)
                        }
                    }
                }
            }
            .padding(Space.margin)
        }
        .navigationTitle("Compare")
    }
}
