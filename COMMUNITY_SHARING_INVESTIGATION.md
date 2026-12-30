> Historical notes for e2624a9. The automatic import described here was superseded. See [current sharing behavior](README.md#sharing-a-report).

# Block The Junk - Community Sharing Investigation

## Problem Statement
User reports that numbers marked as spam are not being shared to the community database (showing "NOT SHARED" status), and needs to verify that spam lists are being updated properly.

## Code Analysis

### 1. Community Sharing Flow

**Location**: `Shared/CommunityClient.swift`, lines 334-422

The `CommunitySubmitter` actor handles community sharing:

```swift
actor CommunitySubmitter {
    static let shared = CommunitySubmitter()
    
    func reportSaved(_ report: JunkReport) async -> CommunityStatus {
        guard JunkStore.report(id: report.id) != nil else { return .notShared }
        let settings = SettingsStore.load(backing: backing)
        guard settings.communityEnabled, report.address != "unknown", !report.address.isEmpty else {
            JunkStore.modify(id: report.id) { $0.community = .notShared }
            return .notShared
        }
        JunkStore.modify(id: report.id) { $0.community = .waiting }
        queue.enqueue(report)
        await drain()
        return JunkStore.report(id: report.id)?.community ?? .waiting
    }
}
```

### 2. Critical Findings

#### Issue 1: Community Sharing Requires Explicit Opt-In
**Location**: `Shared/SharedStorage.swift`, lines 127-175

```swift
struct CommunitySettings: Codable, Equatable {
    var disabledDestinations: Set<String> = []
    var shareCommunityReports = false  // <-- DEFAULT IS FALSE
    var shareUsage = false
    var blockCommunityNumbers = false
    var identifySuspectedSpam = true
    // ...
}
```

**Problem**: Community sharing is **OFF by default** (`shareCommunityReports = false`). Users must explicitly enable it in Settings.

#### Issue 2: Submission Queue May Not Be Draining
**Location**: `Shared/CommunityClient.swift`, lines 364-405

The `drain()` function is called when:
1. A report is saved (`reportSaved()`)
2. App becomes active (`becameActive()`)
3. User toggles community sharing on

**Potential Issue**: If the app is backgrounded or the queue fails to drain, reports stay in `.waiting` state.

#### Issue 3: List Refresh Mechanism
**Location**: `App/CallProtection.swift`, lines 84-214

The community blocklist is refreshed:
- Every 6 hours via background task (`BGAppRefreshTaskRequest`)
- When app becomes active
- When user forces refresh

**Key Code**:
```swift
func refresh(localReports: [JunkReport], settings: CommunitySettings, force: Bool) async {
    if settings.blockCommunityNumbers {
        var cache = CommunityBlocklistStore.load()
        if force || cache.isStale() {  // Stale = older than 6 hours
            do {
                let list = try await CommunityClient.shared.blocklist()
                // ... update cache
            } catch {
                communityFailure = true
            }
        }
    }
}
```

### 3. Server-Side Aggregation

**Location**: `docs/API.md`, lines 38-52

The blocklist requires:
- **Human review approval**
- **Corroboration from at least 3 installations**
- Protected, suppressed, and reassigned numbers are excluded

**API Response**:
```json
{
  "generated_at": 1764100000,
  "threshold": 3,
  "policy": "confirmed",
  "count": 2,
  "numbers": ["+180****0000", "+184****1234"]
}
```

## Root Causes

### Why Numbers Show "NOT SHARED"

1. **Community sharing not enabled**: User hasn't turned on "Share community reports" in Settings
2. **Address is "unknown"**: Report doesn't have a valid phone number
3. **Submission failed**: Network error, rate limit, or server rejection
4. **Queue not drained**: App backgrounded before submission completed

### Why Spam Lists Might Not Update

1. **Background task not running**: iOS may delay or skip `BGAppRefreshTask`
2. **Community blocking disabled**: User hasn't enabled "Block community numbers"
3. **List is fresh**: Cache is less than 6 hours old
4. **Network failure**: Download failed silently

## Solutions

### For Users

1. **Enable community sharing**:
   - Go to Settings (You tab)
   - Turn on "Share community reports"
   - Turn on "Block community numbers" (optional)

2. **Force list refresh**:
   - Pull down to refresh in the Reports list
   - Or wait for automatic 6-hour refresh

3. **Check submission status**:
   - Look for "Waiting to share" or "Shared" status on reports
   - "Not shared" means either sharing is off or submission failed

### For Developers

1. **Add retry logic**: Implement exponential backoff for failed submissions
2. **Improve error visibility**: Show users when submission fails and why
3. **Add manual retry**: Allow users to manually retry failed submissions
4. **Better queue management**: Ensure queue drains on app backgrounding

## Verification Steps

1. Check if community sharing is enabled in app settings
2. Verify reports have valid addresses (not "unknown")
3. Check network connectivity when reports are saved
4. Monitor telemetry for `community_submit` events
5. Verify server is receiving and processing submissions
6. Check if numbers meet the 3-installation threshold

## Code Locations Summary

- **Community sharing logic**: `Shared/CommunityClient.swift` (CommunitySubmitter)
- **Settings storage**: `Shared/SharedStorage.swift` (CommunitySettings)
- **List refresh**: `App/CallProtection.swift` (CallProtection.refresh)
- **Background tasks**: `App/ReportTheJunkApp.swift` (ListRefresh)
- **API documentation**: `docs/API.md`

## Recommendations

1. **Add user education**: Better onboarding about community sharing opt-in
2. **Improve status visibility**: Show why a report is "Not shared"
3. **Add manual submission**: Allow users to manually submit failed reports
4. **Monitor server health**: Ensure blocklist endpoint is reliable
5. **Add diagnostics**: Log submission failures for debugging