import ExtensionFoundation
import Foundation
import IdentityLookup

@main
struct BlockTheJunkLiveCallerIDLookup: LiveCallerIDLookupProtocol {
    var context: LiveCallerIDLookupExtensionContext {
        let configuration = Bundle.main.object(forInfoDictionaryKey: "NSPIRConfiguration") as? [String: String]
        let unavailable = URL(string: "https://unconfigured.invalid")!
        return LiveCallerIDLookupExtensionContext(
            serviceURL: configuredURL(configuration?["PIRServerURL"]) ?? unavailable,
            tokenIssuerURL: configuredURL(configuration?["PrivacyPassIssuerURL"]) ?? unavailable,
            userTierToken: Data()
        )
    }

    private func configuredURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}
