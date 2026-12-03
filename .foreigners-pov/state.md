# Project state

Updated: 2026-12-03

## Now
- Stage: Glyo 1.0.0 published on GitHub (notarized DMG, update feed, README with screenshots); waiting for Ashik's M7 test of the installed copy
- Size: medium (action ring redesign)
- Problem as asked: Copy/Paste/Undo bubbles are unclear and seem not to work. Add app bubbles (e.g. Brave) that fan out a half circle of that app's options on hover.
- Problem as framed (proposed): every ring bubble should go somewhere or act on something you can see. Groups (More, apps, Windows, Clipboard) open as a half-circle fan outward from their bubble, instead of replacing the whole ring.
- Next checkpoint: Ashik installs 1.0.0 from GitHub and runs docs/testing.md, "M7 Release"

## Project signals
- Code: yes (Swift, App/Ring/)
- Brief or spec: docs/PRD.md, CLAUDE.md
- Analytics or tracking: none (no telemetry by design)
- Live: no

## Success criteria
- (to define after framing)
- The one number:
- Constraints: public APIs only; own visual design; RT thread untouched (ring runs on main)
- Out of scope:

## Principles
- A ring bubble must do something visible, or reach something the keyboard can't reach easily.

## Parked
| Item | Raise at stage | Why parked |
|---|---|---|
| Browser tabs in an app fan (Brave/Chrome AppleScript) | after app fans ship | needs Automation permission per browser |

## Visual executor
- Skill: none yet (ring is drawn in SwiftUI in App/Ring/RingView.swift)
