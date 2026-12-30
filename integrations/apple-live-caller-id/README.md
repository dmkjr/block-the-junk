# Live Caller ID Lookup preview

The preview extension source is compiled independently. The production iOS app does not embed this extension until its service and token issuer are validated.

In Apple's Identity & Trust console, request Live Caller ID Lookup for the existing SiteKings app team. Set up the HTTPS Private Information Retrieval service and Privacy Pass token issuer, then submit both endpoints for Apple validation. Apple's PIR service example is for development and testing. Qualify a production service separately.

## Apple validation request

Open the [Identity & Trust console](https://icloud.developer.apple.com/dashboard/identity)
with the SiteKings developer team selected. Use the existing Block The Junk app,
bundle ID `net.sitekings.reportthejunk`, team `37Y7346V62`. The first rollout is
caller ID labels for corroborated spam. Keep the existing on-device blocking
behavior in place while validating the live service.

Record the private HTTPS PIR service and Privacy Pass issuer URLs once provisioned.
The normal community API and the native Report & Block acknowledgement are
separate services and cannot be used for validation. Submit the supported URLs
through the console and record the request or configuration status in the release
receipt. A console sign-in or a successful compile does not establish validation.

Create an iOS 18 or later Live Caller ID Lookup target from the current Xcode template. Use LiveCallerIDLookupExtension.swift for the target and configure NSPIRConfiguration with the approved PIRServerURL and PrivacyPassIssuerURL. Match user-tier token configuration to the approved server, and keep service credentials out of the app. Embed the target only after live service readiness and signing are verified.

Use export_labels.py to convert a fresh /v1/screening/labels JSON response into a ConstructDatabase text-protobuf input. The preview publishes identification labels only. It does not assign block decisions through the shared lookup dataset. Verify precedence with the on-device personal allowlist before adding any live blocking policy. Run Apple's ConstructDatabase and PIRProcessDatabase against the resulting input as part of the staging service build.

- Apple configuration: https://developer.apple.com/documentation/identitylookup/getting-up-to-date-calling-and-blocking-information-for-your-app
- Apple test service: https://github.com/apple/pir-service-example
