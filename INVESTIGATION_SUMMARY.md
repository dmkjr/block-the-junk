> Historical notes for e2624a9. The automatic import described here was superseded. See [current sharing behavior](README.md#sharing-a-report).

# Block The Junk Community Sharing Investigation

**Date**: 2026-12-11  
**Issue**: Numbers marked as spam not being shared to community database  
**Status**: Analysis Complete

---

## Executive Summary

The issue has been identified: **community sharing is OFF by default**. Users must explicitly enable it in Settings for reports to be shared to the community database.

### Key Findings

1. **Default Setting**: `shareCommunityReports = false` (SharedStorage.swift:129)
2. **Manual Opt-In Required**: Users must enable "Share community reports" in Settings
3. **List Refresh**: Community blocklist updates every 6 hours via background task
4. **Threshold**: Numbers need corroboration from at least 3 installations before appearing in blocklist

---

## Root Cause Analysis

### Why Reports Show "NOT SHARED"

| Cause | Likelihood | Fix |
|-------|------------|-----|
| Community sharing not enabled | **High** | Enable in Settings |
| Address is "unknown" | Medium | Ensure valid phone number |
| Network error | Medium | Check connectivity |
| Queue not drained | Low | App backgrounding issue |

### Why Spam Lists Might Not Update

| Cause | Likelihood | Fix |
|-------|------------|-----|
| Community blocking disabled | **High** | Enable "Block community numbers" |
| Background task delayed | Medium | iOS scheduling |
| List cache fresh (< 6 hours) | Medium | Wait or force refresh |
| Network failure | Low | Check connectivity |

---

## Technical Details

### Community Sharing Flow

```
User marks number as spam
    ↓
Report saved to local vault
    ↓
Check: Is community sharing enabled?
    ↓ NO → Status: "Not shared"
    ↓ YES
Enqueue for submission
    ↓
Submit to https://junk.sitekings.net/v1/reports
    ↓
Status: "Waiting to share" → "Shared"
```

### List Refresh Mechanism

```
iOS BGAppRefreshTask (every 6 hours)
    ↓
Download blocklist from /v1/blocklist
    ↓
Filter for policy: "confirmed"
    ↓
Update local cache
    ↓
Rebuild Call Directory list
    ↓
Reload iOS Call Directory extension
```

### Server-Side Requirements

For a number to appear in the community blocklist:
1. ✅ Reported by at least 3 distinct installations
2. ✅ Passed human review
3. ✅ Not protected, suppressed, or reassigned
4. ✅ Tagged with `policy: "confirmed"`

---

## Recommendations

### For Users

1. **Enable Community Sharing**:
   - Open Block The Junk app
   - Go to "You" tab (Settings)
   - Turn ON "Share community reports"
   - Turn ON "Block community numbers" (optional, for blocking)

2. **Force List Refresh**:
   - Pull down to refresh in Reports list
   - Or tap "Update protection" in Call Protection settings

3. **Verify Submission**:
   - Check report status shows "Shared" or "Waiting to share"
   - "Not shared" means sharing is off or submission failed

### For Developers

1. **Improve User Education**:
   - Add onboarding flow explaining community sharing opt-in
   - Show clear indicators when sharing is disabled

2. **Add Manual Retry**:
   - Allow users to manually retry failed submissions
   - Show submission errors with actionable messages

3. **Better Status Visibility**:
   - Show why a report is "Not shared" (disabled, error, etc.)
   - Add diagnostic information

4. **Monitor Server Health**:
   - Ensure `/v1/blocklist` endpoint is reliable
   - Monitor submission success rates

---

## Code Locations

| Component | File | Lines |
|-----------|------|-------|
| Community Submitter | `Shared/CommunityClient.swift` | 334-422 |
| Settings Storage | `Shared/SharedStorage.swift` | 127-175 |
| List Refresh | `App/CallProtection.swift` | 84-214 |
| Background Tasks | `App/ReportTheJunkApp.swift` | 24-42 |
| API Documentation | `docs/API.md` | 38-52 |

---

## Verification Checklist

- [ ] Confirm user has enabled "Share community reports" in Settings
- [ ] Verify reports have valid addresses (not "unknown")
- [ ] Check network connectivity when reports are saved
- [ ] Monitor telemetry for `community_submit` events
- [ ] Verify server is receiving submissions
- [ ] Check if numbers meet 3-installation threshold
- [ ] Confirm "Block community numbers" is enabled (for blocking)
- [ ] Verify background task is running

---

## Additional Resources

- **Full Analysis**: `COMMUNITY_SHARING_INVESTIGATION.md`
- **API Documentation**: `docs/API.md`
- **Server Code**: `server/src/index.ts`
- **Community Database**: https://junk.sitekings.net

---

## Next Steps

1. **User Action**: Enable community sharing in app settings
2. **Monitor**: Check if new reports show "Shared" status
3. **Verify**: Confirm blocklist updates are occurring
4. **Test**: Submit test report and verify it appears in database
5. **Document**: Update user guide with community sharing instructions

---

**Investigation by**: Hermes Agent  
**Repository**: https://github.com/dmkjr/block-the-junk  
**License**: Mozilla Public License 2.0