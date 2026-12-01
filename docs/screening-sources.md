# Block The Junk call screening sources

| Source ID | Publisher | Source | Use in the app |
| --- | --- | --- | --- |
| community | Block The Junk | Community reports and the owner review queue | Labels for recent corroborated reports and optional blocking for approved reports |
| fcc | FCC | [Unwanted calls dataset](https://opendata.fcc.gov/Consumer/Consumer-Complaints-Data-Unwanted-Calls/vakf-fz8e) | Suspected spam labels |
| ftc | FTC | [Do Not Call API](https://www.ftc.gov/developer/api/v0/endpoints/do-not-call-dnc-reported-calls-data-api) and [official CSVs](https://www.ftc.gov/policy-notices/open-government/data-sets/do-not-call-data) | Suspected spam labels |

The FCC input uses reported caller ID and issue date. The FTC input uses the number reported as originating the call, and the call date when present. The importer accepts normal US phone numbers, discards complaints over 30 days old, retains only the normalized number, aggregate report count and most recent date, and caps each source at 10,000 candidates. Set FTC_API_KEY to use the official paginated API. It reads the newest complaints first, sequentially, up to 400 pages of 50, and stops without retrying if the API rate limit is reached, keeping a snapshot only if at least 20 pages were read. Without an API key, the FTC importer checks up to ten recent official CSVs. It also accepts official CSVs already downloaded by an operator. Source snapshots expire after 48 hours. The Worker publishes a suspected number after two report records across the available sources and filters protected numbers. The sources contain unverified complaints. These records produce an optional caller ID label and are separate from automatic blocking, the three-report iPhone search entitlement, and the community-only public CSV. The combined public CSV links from GitHub and includes qualifying FCC and FTC screening signals with counts by source.

The iPhone rebuilds both Call Directory lists when it refreshes. Always allow wins over Block The Junk’s block and label entries. The app downloads immutable snapshots instead of calling a third party at ring time. iOS stores the loaded directory; the app removes expired labels on refresh and the extension excludes expired data on reload. A phone that has not opened or reloaded the app may keep its last iOS-loaded labels until the next reload.

## Release and ingestion

Apply migration 0003 before deploying the Worker. Configure a distinct random SCREENING_IMPORT_TOKEN on the existing Worker and through the approved secret store for the importer. Keep the token server-side. Run server/tools/import_screening.py for each source daily after the FTC publication window, independently, from a SiteKings-owned runner. Without the publish flag it prints counts only. The publish flag replaces only that source after validation. Source failures retain the prior snapshot until it expires. Keep FTC and FCC failures separately visible.

For the m5-studio LaunchAgent, install both Python tools to the stable path in server/launchd/net.sitekings.block-the-junk-screening.plist and provision the JSON file there with SCREENING_IMPORT_TOKEN and FTC_API_KEY. Keep the file owner-only. Run run_screening_imports.py with --check-config and the JSON path before loading the agent. Install the scheduler only after both credentials are available. The imports run independently so one source failure cannot prevent a refresh of the other.

Verify the source output, protected-number exclusion, unauthorized writes, and the label count before enabling device tests. The production snapshot is empty until an import runs successfully. Exercise an on-device allowlist, a label-only number, a community-blocked number, and an iOS 26 unknown caller using approved test numbers. Recording or listening to a call is outside this functionality.

## Live Caller ID Lookup preview

See integrations/apple-live-caller-id for the separately compiled extension and Apple's dataset exporter. The preview is not embedded in the production project. The private server, issuer, Apple endpoint validation, and physical-device test are required before enablement.
