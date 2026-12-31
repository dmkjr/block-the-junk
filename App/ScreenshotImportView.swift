import SwiftUI

/// Shown when a call-history screenshot was shared into Block The Junk.
///
/// The Share extension already read the numbers on device. This screen lists every number it
/// found, each starting selected; the user de-selects anything they do not want acted on. Blocking
/// and saving a report are separate choices. Nothing is uploaded unless the user submits a report.
struct ScreenshotImportView: View {
    let numbers: [String]
    let closeAction: () -> Void

    @EnvironmentObject private var model: AppModel
    @State private var selected: Set<Int64> = []
    @State private var didLoad = false
    @State private var blockedCount = 0

    private var entries: [Entry] {
        numbers.compactMap { number in
            guard let value = BlocklistBuilder.phoneNumber(from: number),
                  value >= BlocklistBuilder.minimumBlockable else { return nil }
            return Entry(id: value, display: Entry.pretty(value))
        }
    }

    private struct Entry: Identifiable {
        let id: Int64
        let display: String
        var address: String { "+\(id)" }

        static func pretty(_ value: Int64) -> String {
            let digits = String(value)
            guard digits.count == 11, digits.hasPrefix("1") else { return "+\(value)" }
            let area = digits.dropFirst().prefix(3)
            let middle = digits.dropFirst(4).prefix(3)
            let last = digits.suffix(4)
            return "+1 (\(area)) \(middle)-\(last)"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                JunkBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        introCard
                        if entries.isEmpty {
                            emptyCard
                        } else {
                            selectionCard
                            ForEach(entries) { entry in
                                row(for: entry)
                            }
                        }
                        SiteKingsMark()
                    }
                    .padding(18)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Numbers from the image")
            .navigationBarTitleDisplayMode(.inline)
            .junkNavigationStyle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: closeAction)
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                selected = Set(entries.map(\.id))
            }
        }
    }

    private var introCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow(text: "Read on this phone")
                Text("Numbers were read from the image on this device. The image itself is never kept or uploaded. Deselect anything you do not want to act on. Block selected callers, or choose Report spam to save a report and review filing.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }

    private var selectionCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button("Select all") { selected = Set(entries.map(\.id)) }
                        .buttonStyle(.bordered)
                    Button("Clear all") { selected = [] }
                        .buttonStyle(.bordered)
                }
                Button {
                    blockedCount = model.setPersonalBlocks(Array(selected), blocked: true)
                    closeAction()
                } label: {
                    Label("Block \(selected.count) selected", systemImage: "hand.raised.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .foregroundStyle(JunkTheme.ink)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(JunkTheme.mint)
                                .shadow(color: JunkTheme.mint.opacity(0.24), radius: 16, y: 8)
                        )
                }
                .buttonStyle(.plain)
                .disabled(selected.isEmpty)
                .accessibilityIdentifier("screenshotImport.block")
                if blockedCount > 0 {
                    Text("Blocked \(blockedCount) caller\(blockedCount == 1 ? "" : "s").")
                        .font(.caption)
                        .foregroundStyle(JunkTheme.mint)
                }
            }
        }
    }

    private func row(for entry: Entry) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: selected.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected.contains(entry.id) ? JunkTheme.mint : JunkTheme.secondaryText)
                    Text(entry.display)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(JunkTheme.text)
                    Spacer()
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if selected.contains(entry.id) { selected.remove(entry.id) }
                    else { selected.insert(entry.id) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.display)
                .accessibilityAddTraits(selected.contains(entry.id) ? .isSelected : [])
                .accessibilityIdentifier("screenshotImport.row.\(entry.id)")
                NavigationLink {
                    AddView(caller: entry.address, source: "share", closeAction: closeAction)
                } label: {
                    Label("Report spam", systemImage: "doc.text")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("screenshotImport.report.\(entry.id)")
            }
        }
    }

    private var emptyCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("No phone numbers were found in that image.").font(.headline)
                Text("You can still report the caller by hand from the Protect tab.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }
}