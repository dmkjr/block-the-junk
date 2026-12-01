import IdentityLookup

/// Decides on this iPhone. There is no network entitlement or report URL, so texts never leave the device.
final class MessageFilterExtension: ILMessageFilterExtension {}

extension MessageFilterExtension: ILMessageFilterQueryHandling {
    func handle(_ request: ILMessageFilterQueryRequest, context: ILMessageFilterExtensionContext,
                completion: @escaping (ILMessageFilterQueryResponse) -> Void) {
        let response = ILMessageFilterQueryResponse()
        response.action = .none
        // No readable settings means no Always Allow list, so let everything through.
        if SharedStorage.isReadable {
            let verdict = MessageFilter.classify(
                sender: request.sender, body: request.messageBody,
                settings: MessageFilterSettings.load(), lists: MessageFilterLists.load()
            )
            if verdict.isJunk { response.action = .junk }
        }
        completion(response)
    }
}
