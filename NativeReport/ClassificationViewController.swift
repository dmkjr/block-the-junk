import IdentityLookup
import IdentityLookupUI
import SwiftUI

final class ClassificationViewController: ILClassificationUIExtensionViewController {
    private var evidence: [NativeCommunication] = []
    private var blockSender = false
    private var response: ILClassificationResponse?

    override func prepare(for request: ILClassificationRequest) {
        if let calls = request as? ILCallClassificationRequest {
            evidence = calls.callCommunications.map {
                NativeCommunication(kind: "call", sender: $0.sender, receivedAt: $0.dateReceived, body: nil)
            }
        } else if let messages = request as? ILMessageClassificationRequest {
            evidence = messages.messageCommunications.map {
                NativeCommunication(kind: "text", sender: $0.sender, receivedAt: $0.dateReceived, body: $0.messageBody)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let sender = Set(evidence.map(\.address))
        let canBlock = sender.count == 1 && sender.contains { address in
            if let number = BlocklistBuilder.phoneNumber(from: address) {
                return number >= BlocklistBuilder.minimumBlockable
            }
            return address.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
        }
        let content = ClassificationView(
            source: evidence.first?.kind == "call" ? "Phone" : "Messages",
            senders: sender.sorted(),
            count: evidence.count,
            canBlock: canBlock,
            onBlockChanged: { [weak self] in self?.blockSender = $0 }
        )
        let child = UIHostingController(rootView: content)
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        child.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        extensionContext.isReadyForClassificationResponse = !evidence.isEmpty
    }

    override func classificationResponse(for request: ILClassificationRequest) -> ILClassificationResponse {
        if let response { return response }
        let saved = JunkStore.addNativeCommunications(evidence)
        let action: ILClassificationAction = saved && blockSender ? .reportJunkAndBlockSender : .none
        let result = ILClassificationResponse(action: action)
        if action == .reportJunkAndBlockSender { result.userInfo = [:] }
        response = result
        return result
    }
}

private struct ClassificationView: View {
    let source: String
    let senders: [String]
    let count: Int
    let canBlock: Bool
    let onBlockChanged: (Bool) -> Void
    @State private var block = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Report to Block The Junk", systemImage: "shield.lefthalf.filled")
                    .font(.title2.bold())
                if count > 0 {
                    Text(count == 1 ? "Selected in \(source)" : "\(count) items selected in \(source)")
                        .foregroundStyle(.secondary)
                    Text(senders.joined(separator: ", ")).font(.headline)
                        .textSelection(.enabled)
                    Text("Tap Done to save the selected evidence on this iPhone. Open Block The Junk to review it and file a complaint.")
                    if canBlock {
                        Toggle("Also block sender on this iPhone", isOn: $block)
                            .onChange(of: block) { _, value in onBlockChanged(value) }
                        if block {
                            Text("iOS will ask you to confirm the block. You can manage it in Blocked Contacts in Settings.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("No call or message was included. Cancel and try choosing Report again.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }
}
