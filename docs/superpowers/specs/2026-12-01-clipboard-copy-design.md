# Clipboard Copy Compatibility Design

## Problem

Dashboard copy actions call `navigator.clipboard.writeText` directly in several pages. Browsers deny that API in insecure contexts such as an HTTP dashboard opened over a LAN address, so users see copy failures despite the application already having a fallback helper.

## Design

Use the existing `copyToClipboard` utility as the single clipboard implementation. It should try the modern Clipboard API when available, then use a temporary textarea and `document.execCommand('copy')` as a fallback. The fallback must verify the command result and always clean up the temporary element. Return `true` only when a copy operation reports success; return `false` for unsupported or failed paths.

All copy actions in Models, Users, API Keys, Settings, Enterprise details, and Logs should call the shared helper. Existing per-page success and failure messages remain intact, but success is shown only when the helper returns `true`. The logs drawer should likewise show its copied state only after confirmed success.

## Testing

Add focused unit tests for the shared utility: modern API success, modern API rejection with successful fallback, and failure when neither path succeeds. Run the focused test, dashboard test suite, typecheck, lint, and production build where the available environment permits.

## Scope

This change is limited to clipboard handling in the dashboard. It does not change server routes, deployment security settings, or unrelated working-tree changes.