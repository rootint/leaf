# Leaf Metal vs Sublime Text 4 power benchmark (2026-12-15)

Run on an M4 Pro MacBook Pro running macOS 27.2.1 on battery at 69%. Both apps had the same 272 KB Markdown file open in the same 1120×792 window. The run order was A/B/B/A with baselines at the start and end. Driver: `drive.swift`. Raw data: `run1/` and `power.log`. Summary: `python3 analyze.py run1 power.log`.

Each round: 40 s idle with the app frontmost and the caret visible. Then 40 s of synthetic typing at 8 chars/s at the top of the file. Then 30 s of pixel scrolling at 60 events/s.

| Mean of 2 rounds | Leaf Metal | Sublime Text |
| --- | --- | --- |
| Idle, app CPU energy | ~0 mW | ~0 mW |
| Typing, app CPU energy | 2.9 mW | 8.3 mW |
| Typing, CPU | 2.9 % | 6.4 % |
| Typing, wakeups/s | 7 | 28 |
| Typing, system GPU power | 20 mW | 27 mW |
| Typing, WindowServer energy impact | 11 | 22 |
| Scrolling, app CPU energy | 5.5 mW | 37.6 mW |
| Scrolling, CPU | 9 % | 21 % |
| Scrolling, wakeups/s | 27 | 154 |
| Scrolling, system GPU power | 54 mW | 122 mW |
| Scrolling, WindowServer energy impact | 36 | 76 |
| Footprint, before typing → after typing | 59 → 176 MB | 435 → 632 MB |
| Disk writes while typing | ~75 KB/s (autosave) | 0 |

Idle system GPU power was about 3 mW. Whole-system battery draw was 7.1 to 9.6 W, mostly the display. The battery gauge only updates about once a minute, so it cannot resolve these differences.
