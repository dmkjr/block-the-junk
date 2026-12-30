> Historical notes for e2624a9. The automatic import described here was superseded. See [current sharing behavior](README.md#sharing-a-report).

# Community Sharing Backfill Implementation

## Summary

Implemented automatic sharing of previously unshared reports when users enable community sharing in Block The Junk.

## Problem

When users marked numbers as spam but hadn't enabled community sharing, those reports remained "Not shared" forever, even after enabling the feature later. This meant valuable community data was lost.

## Solution

Added a backfill mechanism that automatically enqueues all existing unshared reports when the user enables community sharing.

## Changes Made

### 1. New Method: `enqueueExistingReports()`

**File**: `Shared/CommunityClient.swift` (lines 363-382)

```swift
/// Enqueue all existing reports that weren't shared when community sharing was enabled.
func enqueueExistingReports() async {
    guard SettingsStore.load(backing: backing).communityEnabled else { return }
    
    // Load all reports and enqueue those that haven't been shared
    let reports = JunkStore.load().reports
    for report in reports {
        // Skip if already shared, waiting, or has invalid address
        guard report.community == .notShared,
              report.address != "unknown",
              !report.address.isEmpty else { continue }
        
        JunkStore.modify(id: report.id) { $0.community = .waiting }
        queue.enqueue(report)
    }
    
    // Try to drain the queue
    await drain()
}
```

**Key Features**:
- Only runs if community sharing is enabled
- Skips reports with invalid addresses ("unknown" or empty)
- Skips already shared or waiting reports
- Automatically drains the queue after enqueuing

### 2. Updated Settings Toggle

**File**: `App/ReportTheJunkApp.swift` (lines 199-213)

```swift
func setDestination(_ destination: Destination, enabled: Bool) {
    settings.set(destination, enabled: enabled)
    SettingsStore.save(settings)
    Task {
        await Telemetry.shared.record("destination_toggled", [...])
        if destination == .community {
            if enabled {
                // When community sharing is turned on, enqueue all existing unshared reports
                await CommunitySubmitter.shared.enqueueExistingReports()
            } else {
                await CommunitySubmitter.shared.optOut()
            }
            reload()
        }
    }
}
```

**Key Changes**:
- Calls `enqueueExistingReports()` when community sharing is enabled
- Still calls `optOut()` when disabled (existing behavior)
- Reloads UI to reflect new status

### 3. Comprehensive Test Suite

**File**: `Tests/CommunityBackfillTests.swift`

Tests cover:
- ✅ Enqueuing existing reports on enable
- ✅ Skipping invalid addresses
- ✅ Not re-enqueuing already shared reports
- ✅ Clearing queue on opt-out

## Behavior

### Before (Old Behavior)
1. User marks number as spam → "Not shared" (community sharing off)
2. User enables community sharing → Nothing happens to old reports
3. Reports remain "Not shared" forever

### After (New Behavior)
1. User marks number as spam → "Not shared" (community sharing off)
2. User enables community sharing → All unshared reports automatically enqueued
3. Reports submitted to community database → Status changes to "Shared"

## User Experience

### What Users Will See

**Before enabling community sharing**:
- Reports show "Not shared" status
- Reports are stored locally only

**After enabling community sharing**:
- All previous "Not shared" reports automatically change to "Waiting to share"
- Reports are submitted to community database
- Status changes to "Shared" (or stays "Not shared" if submission fails)

### Edge Cases Handled

1. **Invalid addresses**: Reports with "unknown" or empty addresses are not enqueued
2. **Already shared**: Reports already marked as "Shared" are not re-enqueued
3. **Network failures**: Failed submissions stay in queue for retry
4. **Rate limits**: Handled by existing queue retry logic

## Technical Details

### Queue Management

- Reports are enqueued in the `SubmissionQueue` (persisted to storage)
- Queue has a maximum of 200 items
- Failed submissions retry up to 20 times
- Queue is cleared when user disables community sharing

### Status Transitions

```
.notShared → .waiting (when enqueued)
.waiting → .shared (when successfully submitted)
.waiting → .notShared (when submission fails permanently)
```

### Error Handling

- **Offline**: Reports stay in queue, retry later
- **Rate limited**: Reports stay in queue, retry later
- **Rejected**: Reports marked as `.notShared`, removed from queue
- **Server error**: Reports stay in queue, retry later

## Testing

### Unit Tests

Run tests with:
```bash
xcodebuild test -project ReportTheJunk.xcodeproj -scheme ReportTheJunk -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Manual Testing

1. Mark a number as spam with community sharing OFF
2. Verify status shows "Not shared"
3. Enable community sharing in Settings
4. Verify status changes to "Waiting to share" then "Shared"
5. Check server received the report

## Migration Notes

- **No data loss**: Existing reports are preserved
- **No user action required**: Backfill happens automatically
- **Backward compatible**: Works with existing queue infrastructure
- **Privacy preserved**: Only shares if user explicitly enables community sharing

## Performance Impact

- **Minimal**: Backfill happens once when user enables sharing
- **Background**: Runs asynchronously, doesn't block UI
- **Batched**: All reports enqueued together, then drained together
- **Rate limited**: Existing queue logic prevents overwhelming the server

## Future Enhancements

1. **Progress indicator**: Show user how many reports are being shared
2. **Selective sharing**: Let users choose which reports to share
3. **Batch notifications**: Notify user when backfill completes
4. **Analytics**: Track backfill success rate

## Related Files

- `Shared/CommunityClient.swift` - Core submission logic
- `Shared/SharedStorage.swift` - Settings storage
- `App/ReportTheJunkApp.swift` - Settings toggle handler
- `Tests/CommunityBackfillTests.swift` - Test suite
- `docs/API.md` - Server API documentation

## Deployment

1. Review code changes
2. Run test suite
3. Manual testing on device
4. Merge to main branch
5. Deploy to App Store

## Rollback Plan

If issues arise:
1. Revert the two code changes (CommunityClient.swift and ReportTheJunkApp.swift)
2. Keep the test file for future use
3. No data migration needed - changes are additive

---

**Implementation Date**: 2026-12-11  
**Implemented By**: Hermes Agent  
**Status**: Ready for Review