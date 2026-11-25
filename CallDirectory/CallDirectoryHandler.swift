import CallKit

final class CallDirectoryHandler: CXCallDirectoryProvider {
    override func beginRequest(with context: CXCallDirectoryExtensionContext) {
        // Always load the full list. An incremental request starts from the previous entries,
        // so clear them first; this keeps removals (opt-outs, deleted community numbers) correct.
        if context.isIncremental {
            context.removeAllBlockingEntries()
        }
        // CallKit requires ascending, unique numbers; never block anything shorter than 10 digits.
        for number in BlocklistBuilder.merge(BlocklistStore.load().numbers) {
            context.addBlockingEntry(withNextSequentialPhoneNumber: number)
        }
        context.completeRequest()
    }
}
