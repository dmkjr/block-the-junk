import Foundation

/// Seeds `-demo-data` launches with a realistic, fake, in-memory vault for App Store screenshots.
enum DemoData {
    static let labels: [Int64] = [12125550100, 12125550101]

    static func install() {
        JunkStore.useMemory(vault())
        var settings = CommunitySettings()
        settings.set(.community, enabled: true)
        SettingsStore.save(settings)
        let now = Date()
        let community = DemoNumbers.community.compactMap(BlocklistBuilder.phoneNumber(from:))
        CommunityBlocklistStore.save(CommunityBlocklistCache(numbers: community, fetchedAt: now.addingTimeInterval(-42 * 60)))
        ScreeningLabelsStore.save(ScreeningLabelsStore.sourceKey, numbers: labels, expiresAt: now.addingTimeInterval(3600))
        if ProcessInfo.processInfo.arguments.contains("-demo-screenshot") {
            ScreenshotImport.pending(numbers: ["+18435550181", "+18435550182"])
        }
    }

    static func vault(now: Date = Date()) -> Vault {
        var vault = Vault()
        vault.profile.first = "Alex"
        vault.profile.last = "Rivera"
        vault.profile.street = "125 Meeting Street"
        vault.profile.city = "Charleston"
        vault.profile.state = "SC"
        vault.profile.zip = "29401"
        vault.profile.phone = "(843) 555-0142"
        vault.profile.email = "alex.rivera@example.com"

        func report(_ minutesAgo: Double, _ kind: String, _ address: String, _ body: String,
                    note: String = "", community: CommunityStatus = .shared, done: [Destination] = []) -> JunkReport {
            JunkReport(
                id: UUID(), remoteID: community == .shared ? 1 : nil,
                createdAt: now.addingTimeInterval(-minutesAgo * 60),
                kind: kind, address: address, body: body, note: note,
                status: "new", confirmation: "", source: "app",
                community: community,
                sharingReason: community == .notShared ? .sharingOff : nil,
                sharingAttempts: community == .waiting ? 0 : nil,
                destinationsSent: done.map(\.rawValue),
                carrierReportSentAt: done.contains(.carrier7726) ? now.addingTimeInterval(-minutesAgo * 60 + 60) : nil
            )
        }

        vault.reports = [
            report(12, "text", "+18435550199",
                   "USPS: Your package is on hold due to an incomplete address. Update within 24 hours: https://usps-redelivery-help.example/track",
                   community: .shared),
            report(95, "call", "+18035550123",
                   "Recorded voice about extending my car warranty. Said it was the final notice.",
                   note: "Pressed 1 and the agent hung up when asked for the company name.", done: [.fcc]),
            report(60 * 5, "email", "billing@secure-acct-alerts.example",
                   "Your account has been suspended. Verify your payment details within 48 hours to avoid closure.",
                   community: .waiting),
            report(60 * 26, "call", "+18645550147",
                   "Caller claimed to be from the electric company and threatened a shutoff today unless I paid by gift card.",
                   done: [.fcc, .ftc]),
            report(60 * 49, "text", "+17045550188",
                   "Congrats! You've been selected for a $1,000 Walmart gift card. Claim now, reply STOP to end.", done: [.carrier7726]),
            report(60 * 74, "call", "+19125550164",
                   "Silent call, then a robotic voice about lowering my credit card interest rate."),
            report(60 * 120, "text", "+14045550111",
                   "Hi, is this Jordan? Sorry, wrong number. Nice to meet you anyway!",
                   community: .notShared),
        ]
        return vault
    }
}
