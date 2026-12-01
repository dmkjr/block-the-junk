import CallKit

final class CallDirectoryHandler: CXCallDirectoryProvider {
    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        // Always load the full list. An incremental request starts from the previous entries,
        // so clear them first; this keeps removals (opt-outs, deleted community numbers) correct.
        if context.isIncremental {
            context.removeAllBlockingEntries()
            context.removeAllIdentificationEntries()
        }
        // CallKit requires ascending, unique numbers; never block anything shorter than 10 digits.
        let settings = SettingsStore.load()
        BlockedPrefixes.forEachBlocked(
            numbers: BlocklistBuilder.merge(BlocklistStore.load().numbers),
            prefixes: settings.blockedPrefixes, allowed: settings.allowedCallNumbers
        ) { context.addBlockingEntry(withNextSequentialPhoneNumber: $0) }
        if let labels = ScreeningLabelsStore.load(ScreeningLabelsStore.directoryKey), labels.expiresAt > Date() {
            for number in BlocklistBuilder.merge(labels.numbers) {
                context.addIdentificationEntry(withNextSequentialPhoneNumber: number, label: "Suspected spam")
            }
        }
        context.completeRequest()
    }
}
