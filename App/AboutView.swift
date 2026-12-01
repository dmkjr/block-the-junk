import SwiftUI

struct AboutView: View {
    var body: some View {
        ZStack {
            JunkBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    JunkCard {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 8) {
                                Eyebrow(text: "Our goal")
                                Text("Help end cold calls, robocalls and spam.")
                                    .font(.title2.bold())
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("about.goal")
                                Text("Your phone should ring because someone you want to hear from is calling. Blocking helps you today. Reporting gives agencies and carriers evidence they can use to stop callers for everyone.")
                                    .font(.subheadline).foregroundStyle(JunkTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            JunkHeroArtwork(compact: true)
                        }
                    }
                    section("Open source", "chevron.left.forwardslash.chevron.right", JunkTheme.sky, [
                        "The code for this app and its server is public under the Mozilla Public License 2.0.",
                        "Anyone can read it, check our privacy claims, suggest fixes or build on it.",
                        "Reviewed spam numbers are published as open data, without messages or reporter IDs.",
                    ]) {
                        link("Read the source code", ServiceEndpoint.source, "about.source")
                        link("See the open data", ServiceEndpoint.openData, "about.data")
                    }
                    section("Privacy first", "hand.raised.fill", JunkTheme.mint, [
                        "No account, ads, trackers or third-party SDKs.",
                        "The app can’t see your call history, contacts or calls. Texts are filtered on this iPhone and never uploaded by the filter.",
                        "Your name and address stay on this iPhone and go only into complaints you send.",
                        "Community sharing and usage statistics start off. You can delete what you shared at any time.",
                    ]) {
                        NavigationLink { PrivacyView() } label: { row("See exactly what is shared", "chevron.right") }
                            .accessibilityIdentifier("about.privacy")
                        link("Read the privacy policy", ServiceEndpoint.privacyPolicy, "about.policy")
                    }
                    section("Free, for everyone", "heart.fill", JunkTheme.coral, [
                        "Every feature is free. There are no purchases or subscriptions, and we don’t sell data.",
                        "Built by SiteKings in Charleston, South Carolina. Not affiliated with the FCC, the FTC or any carrier.",
                    ]) {
                        link("Get help or report a wrong number", ServiceEndpoint.support, "about.support")
                    }
                    section("Where the data comes from", "building.columns.fill", JunkTheme.amber, [
                        "Spam labels use consumer complaints published by the FCC and the FTC. Complaints are unverified and caller ID can be faked, so these numbers are labeled, never blocked automatically.",
                        "Community blocking uses only numbers reported by at least three installations and reviewed by a person.",
                    ]) { EmptyView() }
                    Text("Version \(AppEnvironment.appVersion)")
                        .font(.footnote).foregroundStyle(JunkTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                    SiteKingsMark()
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Why we built this")
        .navigationBarTitleDisplayMode(.inline)
        .junkNavigationStyle()
    }

    private func section<Links: View>(_ title: String, _ icon: String, _ color: Color, _ points: [String],
                                      @ViewBuilder links: () -> Links) -> some View {
        JunkCard {
            VStack(alignment: .leading, spacing: 12) {
                Label(title, systemImage: icon).font(.title3.bold()).foregroundStyle(color)
                ForEach(points, id: \.self) { point in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(color).accessibilityHidden(true)
                        Text(point).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
                links()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func link(_ title: String, _ url: URL, _ id: String) -> some View {
        Link(destination: url) { row(title, "arrow.up.right") }.accessibilityIdentifier(id)
    }

    private func row(_ title: String, _ icon: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: icon).font(.caption.bold())
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(JunkTheme.sky)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
