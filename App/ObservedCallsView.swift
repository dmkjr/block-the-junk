import SwiftUI

/// Entry point from the Protect tab: opens the list of calls this iPhone has seen.
struct ObservedCallsLink: View {
    var identifier = "observedCalls.open"

    var body: some View {
        NavigationLink {
            ObservedCallsView()
        } label: {
            JunkCard {
                SettingsLinkRow(
                    title: "Calls this iPhone has seen",
                    detail: "Every call Block The Junk recorded, ready to block",
                    icon: "phone.arrow.up.right",
                    color: JunkTheme.sky
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// Every call CallKit recorded while the app was running, newest first.
///
/// Apple never exposes the system call history to third-party apps, so this list only covers calls
/// that arrived after recording started. Each row offers the same actions as the rest of the app:
/// block the caller, always allow, or file a report. Nothing is uploaded unless the user submits.
struct ObservedCallsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var draftAddress: String?

    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    introCard
                    bulkCard
                    ForEach(model.callObserver.recent) { call in
                        ObservedCallRow(
                            call: call,
                            model: model,
                            onReport: { draftAddress = "+\(call.id)" }
                        )
                    }
                    if model.callObserver.recent.isEmpty {
                        emptyCard
                    }
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Calls this iPhone has seen")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
        .onAppear { model.callObserver.start() }
        .sheet(item: Binding(get: { draftAddress.map { AddressItem(address: $0) } }, set: { draftAddress = $0?.address })) { item in
            AddView(caller: item.address, closeAction: { draftAddress = nil })
        }
    }

    private struct AddressItem: Identifiable {
        let address: String
        var id: String { address }
    }

    private var introCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Eyebrow(text: "Recorded on this iPhone")
                Text("Block The Junk watches every call that arrives or leaves while it is running, even in the background. Each call is logged here the moment it ends.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                Label("Apple does not let any app read the system call history, so this list only covers calls recorded after recording started. It never reads audio, and only the number, time, and direction are kept.", systemImage: "lock.shield.fill")
                    .font(.footnote)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }

    private var bulkCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Block them all").font(.headline)
                Text("Add every recorded caller to your personal block list at once. Numbers already on Always Allow are left alone.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                Button("Block \(blockableCount) recorded callers", systemImage: "hand.raised.fill") {
                    model.setPersonalBlocks(model.callObserver.recent.compactMap(\.number), blocked: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(JunkTheme.mint)
                .foregroundStyle(JunkTheme.ink)
                .disabled(blockableCount == 0)
                .accessibilityIdentifier("observedCalls.blockAll")
            }
        }
    }

    private var blockableCount: Int {
        model.callObserver.recent.compactMap(\.number).count
    }

    private var emptyCard: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Nothing recorded yet").font(.headline)
                Text("Calls show up here as soon as they end. Leave Block The Junk running and your next call will appear.")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
            }
        }
    }
}

private struct ObservedCallRow: View {
    let call: ObservedCall
    let model: AppModel
    let onReport: () -> Void

    private var number: Int64? { call.id }

    var body: some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if !call.wasAnswered {
                        StatusPill(text: "Missed", color: JunkTheme.amber)
                    }
                    Spacer()
                    Text(call.startedAt, style: .time)
                        .font(.caption)
                        .foregroundStyle(JunkTheme.secondaryText)
                }
                Text(call.hasContact ? "Saved contact" : "Unknown caller")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
                Text(number.map { "+\($0)" } ?? "Hidden number")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(JunkTheme.text)
                actions
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let number {
            let blocked = model.settings.personallyBlockedCallNumbers.contains(number)
            let allowed = model.settings.allowedCallNumbers.contains(number)
            if blocked {
                Label("On your block list", systemImage: "hand.raised.fill")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.mint)
                    .accessibilityIdentifier("observedCalls.blocked.\(number)")
            } else if allowed {
                Label("On Always Allow", systemImage: "checkmark.shield")
                    .font(.subheadline)
                    .foregroundStyle(JunkTheme.secondaryText)
            } else {
                HStack(spacing: 8) {
                    Button("Block caller", systemImage: "hand.raised.fill") {
                        model.setPersonalBlock(number, blocked: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(JunkTheme.mint)
                    .foregroundStyle(JunkTheme.ink)
                    .accessibilityIdentifier("observedCalls.block.\(number)")
                    Button("Always allow", systemImage: "checkmark.shield") {
                        model.setAllowedNumber(number, allowed: true)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("observedCalls.allow.\(number)")
                }
            }
            Button("Report", systemImage: "doc.text") {
                onReport()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("observedCalls.report.\(number)")
        }
    }
}