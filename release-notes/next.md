# Report the Junk — Next Release

## Changelog

- Rebuilt the Reports, Report, How it works, detail, and profile screens with a cohesive consumer-shield visual system.
- Added native illustrations, evidence statistics, report status cards, and a three-step explanation of capture, review, and FCC filing.
- Added keyboard Previous, Next, and Done controls to report and profile forms.
- Keeps the Save to evidence log action reachable above the keyboard and automatically scrolls focused fields into view.
- Added explicit paste intake, private-by-default guidance, profile readiness progress, and save confirmation.
- Added regression coverage for keyboard navigation and report submission.

## What to Test

- Open Report, tap the sender field, and use Previous, Next, and Done to move between every field.
- Confirm Save to evidence log stays visible and tappable while the keyboard is open.
- Paste a phone number, text, or email and confirm the sender and type are detected correctly.
- Save a report, open it from Reports, add context, and copy the complaint packet.
- Review How it works and confirm Messages sharing, Shortcuts, privacy limits, and FCC filing are explained clearly.
- Complete the profile using the keyboard controls and confirm the readiness indicator reaches 8/8.
