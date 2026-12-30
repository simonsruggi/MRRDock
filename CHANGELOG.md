# Changelog

## Unreleased

- Checks for updates every hour instead of every 6

## 1.2.1

- RevenueCat figures match the dashboard in every currency: MRR, revenue and history are read in the display currency instead of being converted from dollars at today's rate
- Changing the display currency reloads the chart history in the new currency
- A source whose history can't be read gets a warning in Sources, with the reason: one is enough to stop the whole chart from updating

## 1.2.0

- **MCP server**: Claude, Cursor and other MCP clients can ask MRRDock for MRR, ARR, revenue, subscriptions and MRR history (`MRRDock --mcp`). API keys stay in the Keychain and the tools only read

## 1.1.2

- The same account added twice is counted once: a RevenueCat project entered as `1c0213f5` and as `proj1c0213f5`, or a custom endpoint with the same URL, no longer doubles the MRR. The extra copy is marked DUPLICATE in Sources, and the editor refuses to save a new one
- RevenueCat project IDs are accepted with or without the `proj` prefix

## 1.1.1

- The growth pill follows the selected chart range instead of always comparing with 30 days ago; hidden when history doesn't reach back to the start of the range
- The popover closes on clicks in other apps
- App version in the header; local builds from `build-app.sh` show a DEV badge

## 1.1.0

- Chart ranges: 24H, 7D, 1Y and a custom range picked on a calendar
- The trend now starts where the business did, not where MRRDock was installed: history is backfilled daily from each provider's own MRR series (RevenueCat today; providers that can't answer keep the local readings)
- Readings from the last 48 hours are kept as they come, so the 24H chart has a shape; older ones still collapse to one per day
- The chart plots time on the x-axis instead of position in the array — a year no longer gives today half the width
- `build-app.sh` signs the bundled Sparkle framework, which otherwise refused to load in a locally built app

## 1.0.0

First release.

- Menu bar MRR aggregated across Stripe, RevenueCat, Paddle, Lemon Squeezy, Polar, Dodo Payments, Gumroad (revenue only) and any custom HTTPS endpoint
- Multi-currency conversion with a 12h rate cache; unconvertible amounts reported instead of dropped
- Menu bar modes: MRR, MRR + 30-day change, ARR, 28-day revenue, active subscriptions, per-source cycling, icon only
- 90-day MRR sparkline and "vs 30 days ago" delta from daily local snapshots
- Privacy mode, light/dark/system appearance, 5 min – 6 h refresh interval
- Discord / Slack notifications: MRR milestones and daily summary
- API keys stored in the macOS Keychain; no account, no telemetry
