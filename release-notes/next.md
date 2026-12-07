# Block The Junk — Next Release

## Changelog

- South Carolina complaints now have separate Copy complaint and Sign in or register actions. Sign-in opens in your browser.
- (iOS) FTC ReportFraud fills your U.S. state and ZIP from the details saved in You.

- Added a text message filter that runs on your iPhone, with scam patterns, blocked phrases, political fundraising and email-sender options.
- Block a whole number range, check a number on this iPhone, export your evidence and back up your lists.
- Added Why we built this: open source, privacy first, and our goal to help eliminate cold calling, robocalling and spam.
- Lists refresh in the background. Your log and profile are no longer copied into device backups.
- The number directory contacts our server only when you open it, and screens state plainly when sharing is off.

- Community sharing and usage statistics start off and can be enabled separately.
- Reports and Call Protection show how many unique numbers iPhone has loaded to block or label, with a total across enabled sources.
- Community blocking uses review-confirmed spam. Recent corroborated community and agency reports can appear as suspected-spam labels.
- Carrier spam reports include a Copy sender number action and record when iPhone reports that the text was sent. Where reports go shows the next step for each destination.
- Added a Call Protection shortcut on Reports and step-by-step iPhone settings for junk-call protection and unknown-caller screening.
- Setup and Call Protection show whether iPhone loaded the current list, when it last loaded successfully, and how to retry an update.
- New installs start with suspected-spam labels and can opt into community blocking. Previously saved preferences carry over.
- An individual call report can add its number to Always Allow directly from Entry actions.

- Added optional suspected-spam caller ID labels from recent FTC and FCC reports, an Always allow list, and guidance for iPhone Call Screening.

- Added iPhone number search and reverse lookup for installations with three distinct community-corroborated number reports.

- Rebranded the app as Block The Junk by SiteKings with a new call shield and iPhone icon. Existing reports, settings, sharing, and Call Protection continue on upgrade.

- Added a 30-day anonymous active-installation count under the existing usage statistics setting. Device activity uses a separate random token and the server stores only its keyed hash and the last day it was seen.

- Swipe left to delete unsubmitted evidence or hide filed or pending evidence from your log. The log and complaint forms show corroborating counts from the SiteKings Spam Database.

- FCC and FTC filing sheets close when the agency confirms submission. Attorney general complaints use the state saved in You. South Carolina opens the Department of Consumer Affairs complaint portal.

- The FCC form fills known details as new questions appear, including the caller ID number. Next required field highlights unanswered questions, and FCC validation errors prompt corrections in the app.

- FCC complaints prepared from You prefill the personal filing option and provide a shortcut to the next required field. The user makes the FCC declaration on the official form.

- FCC and FTC Submit actions now show Awaiting receipt until the agency confirms. Existing filings can be recorded separately under Already filed.
- FTC reporting opens inside Report the Junk, selects the unwanted-call form when requested, and prefills the known caller, complaint and profile fields.

- Added an in-app FCC review form that prepares the complaint from You and the evidence log. The user reviews, attests, and submits on the FCC form.
- FCC form retries stay in the app. A failed or interrupted submission is shown separately from an FCC receipt.
- Agency links and older opened-form markers no longer show Done. The FCC row shows Submitted only after the FCC confirmation appears.

- Added on-device caller detection for shared Phone screenshots, with review before saving.

- Improved voicemail caller prefill using the shared caption and audio filename when the standard share title omits the number.

- Added missed-call contact card sharing from Phone, with a choice of which number to log.

- Added a confirmed Delete from log action on Evidence detail.
- Added voicemail and shared audio intake with an editable caller number.

- Removed accounts. There is no sign-up, sign-in, or password, and the app no longer talks to the private test server.
- Your name, address, phone, and email stay only on this iPhone and fill the complaint text you send yourself. Existing logs carry over; old account details are dropped.
- Added the shared community database at junk.sitekings.net. Each saved report (sender, message, type, time) is shared automatically in the background from the app, the Share sheet, and Shortcuts, with an offline retry queue.
- Reports now show Shared, Waiting to share, or Not shared, and the report detail shows how many people reported the same sender.
- Added Where reports go: the community database, FCC complaint, FTC (Do Not Call / ReportFraud), carrier spam report to 7726, APWG phishing, and state attorney general. All start on, each can be turned off.
- After saving a report, Send to more places lists the one-tap places that fit that call, text, or email and marks each one done.
- Call Protection can also block numbers corroborated by the community when you enable that option. Numbers shorter than 10 digits are excluded from blocking.
- Added anonymous usage statistics (simple counts, no messages, numbers, or names), on by default with a switch under Privacy.
- Added a Privacy screen with the privacy promise, a Reset anonymous ID button that deletes what this iPhone shared, and a link to the privacy policy.
- First-run setup now has a Where reports go step in place of the account step. Name and address steps can be skipped.
- Added an App Store privacy manifest and removed the insecure-network exception.

- (Android) Screen-reader support: buttons, switches, list rows and headings now have labels and states TalkBack reads as one item each.
- (Android) Setup has an optional, skippable step for the name and address used in complaints. They stay on the phone.
- (Android) Long-press the app icon for Log junk, Log a junk call and Check a text. Share a contact card to report the number that called, or share a screenshot to open the call report (type the number; Android can't read it from the image).
- (Android) The log, evidence screen and complaint text show how many reports the community database holds for a sender you shared.
- (Android) Check a text now says plainly that Android can't filter texts automatically, so it checks a message you paste or share.

## What to Test

- After iPhone loads Call Protection, check that Reports shows block, spam label, and combined counts. Toggle suspected-spam labels and confirm the counts update after the next successful load.
- On a physical iPhone, verify a corroborated but unreviewed number can show a label without blocking. Confirm an approved shared match blocks only when community blocking is enabled, and Always Allow overrides it.
- Open a spam text report and check Ready to send, the prefilled 7726 composer, and Copy sender number. Cancelling leaves the report unsent. Use a controlled test to verify the send time and carrier follow-up guidance.
- Open Reports and tap Set up call protection. Check both iPhone settings paths and verify that Open Call Blocking & Identification opens the extension settings on an iPhone.
- In Call Protection, add and remove a trusted number and verify it overrides Block The Junk’s rules. Enable suspected-spam labels, refresh the list, and confirm a label-only match can still ring. Check the iOS 26 screening instructions.

- Open Reports and tap the search icon. Verify progress for a locked installation. After three distinct reports are corroborated, test area-code search and exact reverse lookup with an approved number.

- Upgrade the existing internal TestFlight app. Check the Block The Junk name and shield icon, the renamed share target, and that previously saved evidence is still present.

- Swipe left on an unsubmitted entry and a shared entry. Confirm Delete removes the draft and Hide removes the submitted entry from view while keeping its submission. For a sender reported from multiple installations, check the count on the row and in a prepared complaint.

- Verify an FCC or FTC receipt closes the filing sheet and shows Submitted in evidence detail. Closing an unsubmitted form leaves the report available.
- Set State in You to South Carolina or SC. Open Attorney general, copy the complaint, and verify that Sign in or register in browser opens the Department of Consumer Affairs login. Verify a different state opens its own consumer protection office, and a blank state opens the directory. Record a state filing only after getting its confirmation.

- Open FCC from a call with a known number. Confirm Caller ID Number fills when that field appears, the advertiser’s phone stays blank, and Next required field guides you to permission, business name, and the declaration as applicable. Check that editing a filled number preserves your change.

- Verify Filing on Behalf of Someone is set to No and remains editable. Tap Next required field to reach the first blank answer or the declaration. Verify the declaration stays unchecked until the user checks it.

- Open FTC from a call, choose Unwanted call, and verify the receiving number and call selection prefill. Try Scam or fraud separately and verify your contact details and evidence are filled as those steps appear. Do not submit test complaints.
- Verify an attempted FCC or FTC submission without confirmation remains Awaiting receipt and that Already filed records a user-confirmed filing without sending another report.

- Open FCC from a call report with a completed You profile, then review the populated fields without submitting a test complaint.
- Close the FCC form or open FTC and confirm that neither shows Submitted. Check an older report previously marked Done and confirm it no longer claims a submission.

- Share a Phone voicemail screenshot with a different callback number in the transcript. Confirm that only the caller in the header is suggested and that Cancel creates no entry.

- Share a voicemail with the caller’s number in the audio filename. Confirm the number prefills, then try a recording without a number and confirm manual entry is available.

- Open a missed call in Phone, tap Share Contact, choose Report the Junk, and confirm the selected number appears in Reports as a call.

- Delete a sample entry from Evidence detail and verify the Reports count updates.
- On an iPhone, share a voicemail from Phone, choose Report the Junk, review the caller number, and confirm the call appears in Reports. The audio stays in Phone.

- Fresh install: complete setup, confirm every place in Where reports go starts on, and that Skip for now works on the name and address steps.
- Upgrade over build 3 with an existing log: confirm your reports and profile are still there and no sign-in appears anywhere.
- Save a call report. Confirm the Send to more places sheet lists FCC, FTC, and Attorney general, and that each opens the right site with the complaint copied.
- Share a spam text from Messages. Confirm it shows Shared (or Waiting to share in Airplane Mode, then Shared after reopening the app online).
- For a text, tap Your carrier (7726) and confirm Messages opens to 7726 with the message filled in.
- For a phishing email, tap APWG and confirm Mail opens to reportphishing@apwg.org.
- Turn off FCC complaint in Where reports go and confirm it no longer appears after saving a report.
- Turn off Report the Junk community database, save a report, and confirm it shows Not shared.
- Open a report that others have reported and confirm the Reported by count appears.
- On an iPhone, enable Junk Call Protection from setup and return to check for Protection on and a Last loaded by iPhone timestamp. Disable the extension in Settings and verify the status changes when you return.
- On a test iPhone with community blocking off, use a second phone you control to test a personally reported number. Turn off community report sharing before creating the test entry. Add that caller through Entry actions › Always allow this caller, wait for protection to reload, and confirm the next test call rings.
- Under Privacy, tap Reset anonymous ID and confirm the confirmation and result message.
- (Android) Turn on TalkBack and swipe through Protect, Log, a report and You: each row reads once with a clear label, switches say On or Off, and headings are reachable by heading navigation.
- (Android) Long-press the launcher icon, run each shortcut, and confirm it opens the report form (or Check a text). Share a contact with two numbers from Contacts and confirm you are asked which one.
- (Android) Share a screenshot from Photos and confirm the call report opens with the note that the number must be typed.
