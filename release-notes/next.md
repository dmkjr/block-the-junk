# Report the Junk — Next Release

## Changelog

- Removed the editable server field. Account setup and sync use the built-in service address.

- Added native Junk Call Protection using Apple’s Call Directory extension. Reported call numbers are normalized into a private on-device database and exact caller-ID matches are blocked before the phone rings.
- Added cross-device protection sync for signed-in users, automatic refresh after reporting a call, enablement status, database counts, and a direct link to iPhone Call Blocking settings.
- Added Call Protection to first-run setup with clear privacy and enablement guidance.
- Added a first-run setup assistant that guides new users through identity, contact information, FCC mailing address, optional account setup, and a final readiness review.
- Saves setup progress on-device and makes the assistant available again from the You screen.
- Rebuilt the Reports, Report, How it works, detail, and profile screens with a cohesive consumer-shield visual system.
- Added native illustrations, evidence statistics, report status cards, and a three-step explanation of capture, review, and FCC filing.
- Added keyboard Previous, Next, and Done controls to report and profile forms.
- Keeps the Save to evidence log action reachable above the keyboard and automatically scrolls focused fields into view.
- Added explicit paste intake, private-by-default guidance, profile readiness progress, and save confirmation.
- Added regression coverage for keyboard navigation and report submission.

## What to Test

- Open You and confirm the account card offers Create account and Sign in without displaying a server address.

- Complete first-run setup, prepare Call Protection, and enable Junk Call Protection in iPhone Settings when prompted.
- Log a call report, update the protection database under You, and confirm its number count and updated time change.
- From a signed-in account, confirm Update database includes call reports saved on another device.
- Place a test call from a number present in the database and confirm iOS blocks it without ringing; confirm an unlisted test number still rings normally.
- On a fresh install, complete the setup assistant and confirm the review shows contact details, filing address, and the correct on-device or signed-in filing status.
- Choose Set up later, then reopen the assistant from You and confirm saved information is restored.
- Create an account or sign in from the assistant and confirm the final review shows sync and in-app filing are ready.
- Open Report, tap the sender field, and use Previous, Next, and Done to move between every field.
- Confirm Save to evidence log stays visible and tappable while the keyboard is open.
- Paste a phone number, text, or email and confirm the sender and type are detected correctly.
- Save a report, open it from Reports, add context, and copy the complaint packet.
- Review How it works and confirm Messages sharing, Shortcuts, privacy limits, and FCC filing are explained clearly.
- Complete the profile using the keyboard controls and confirm the readiness indicator reaches 8/8.
