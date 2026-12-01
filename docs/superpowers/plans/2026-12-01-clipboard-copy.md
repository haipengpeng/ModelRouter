# Clipboard Copy Compatibility Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every dashboard copy action work in insecure HTTP contexts where the modern Clipboard API is unavailable or rejected.

**Architecture:** Centralize copy behavior in the existing `dashboard/src/lib/utils.ts` helper. It will attempt `navigator.clipboard.writeText`, then use a temporary textarea and `document.execCommand('copy')`, reporting success only when a method confirms the operation. All page handlers will use this helper and preserve their existing user-facing messages.

**Tech Stack:** React, TypeScript, Vitest, Vite.

## Global Constraints

- Keep the change limited to dashboard clipboard behavior and focused tests.
- Preserve existing success and failure message wording in each page.
- Do not claim success when `document.execCommand('copy')` returns false.
- Clean up the temporary textarea after fallback attempts.
- Leave unrelated worktree changes untouched.

---

## File Structure

- `dashboard/src/lib/utils.ts`: shared clipboard implementation and existing general utilities.
- `dashboard/src/lib/utils.test.ts`: focused tests for Clipboard API, fallback, and failure behavior.
- `dashboard/src/pages/ModelsPage.tsx`: model and provider copy actions.
- `dashboard/src/pages/UsersPage.tsx`: user API key copy action.
- `dashboard/src/pages/ApiKeysPage.tsx`: API key, endpoint, and configuration copy actions.
- `dashboard/src/pages/SettingsPage.tsx`: runtime settings copy action.
- `dashboard/src/pages/EnterprisePage.tsx`: enterprise detail row copy action.
- `dashboard/src/pages/logs/LogsDrawer.tsx`: log detail copy action and copied state.

### Task 1: Test shared clipboard behavior

**Files:**
- Create: `dashboard/src/lib/utils.test.ts`
- Modify: `dashboard/src/lib/utils.ts`

**Interfaces:**
- Produces: `copyToClipboard(text: string): Promise<boolean>`, returning true only when the Clipboard API or fallback confirms a copy.

- [ ] **Step 1: Write failing utility tests**

Add Vitest tests that install and restore `navigator.clipboard` and `document.execCommand` per test. Cover: Clipboard API resolves and returns true without using fallback; Clipboard API rejects but `execCommand` returns true and returns true; both methods fail/are unavailable and returns false. For fallback, assert the selected textarea contains the input text and is removed from the document after completion.

- [ ] **Step 2: Run focused tests and confirm expected failures**

Run: `cd dashboard && npm test -- src/lib/utils.test.ts`
Expected: tests fail because the existing helper reports success without checking `execCommand`, and the fallback path is not reliably guarded for unavailable APIs.

- [ ] **Step 3: Implement confirmed fallback semantics**

Update `copyToClipboard` to guard access to `navigator.clipboard?.writeText`, return true when it resolves, and otherwise create a textarea, append/select it, call `document.execCommand('copy')`, return its boolean result, and remove the textarea in a `finally` block. Catch unavailable/throwing APIs and return false.

- [ ] **Step 4: Run focused tests**

Run: `cd dashboard && npm test -- src/lib/utils.test.ts`
Expected: all utility behavior tests pass.

### Task 2: Route dashboard copy actions through the shared helper

**Files:**
- Modify: `dashboard/src/pages/ModelsPage.tsx`
- Modify: `dashboard/src/pages/UsersPage.tsx`
- Modify: `dashboard/src/pages/ApiKeysPage.tsx`
- Modify: `dashboard/src/pages/SettingsPage.tsx`
- Modify: `dashboard/src/pages/EnterprisePage.tsx`
- Modify: `dashboard/src/pages/logs/LogsDrawer.tsx`

**Interfaces:**
- Consumes: `copyToClipboard(text: string): Promise<boolean>` from `@/lib/utils`.

- [ ] **Step 1: Use the helper in page-level copy handlers**

Import `copyToClipboard` in ModelsPage, UsersPage, ApiKeysPage, and SettingsPage. Replace direct `navigator.clipboard.writeText` calls with `const copied = await copyToClipboard(value)`. Show each existing success message only when `copied` is true; otherwise show its existing failure message. In EnterprisePage's `DetailRow`, use the helper and preserve its success toast, but show a failure toast if the copy returns false or throws.

- [ ] **Step 2: Use the helper in the logs drawer**

Remove the local `copyToClipboard` implementation from `LogsDrawer.tsx` and import the shared helper. Make the local wrapper return a boolean, and set the copied indicator only if that boolean is true. Ensure failure leaves the button in the uncopied state.

- [ ] **Step 3: Search for remaining direct clipboard calls**

Run: `rg -n 'navigator\.clipboard\.writeText|execCommand\(.copy.' dashboard/src`
Expected: direct Clipboard API and legacy API usage exists only in `dashboard/src/lib/utils.ts` and utility tests.

### Task 3: Verify dashboard behavior and build

**Files:**
- No additional files expected.

- [ ] **Step 1: Run utility and dashboard tests**

Run: `cd dashboard && npm test`
Expected: all Vitest tests pass.

- [ ] **Step 2: Run typecheck and lint**

Run: `cd dashboard && npm run typecheck && npm run lint`
Expected: both complete without errors.

- [ ] **Step 3: Run production build**

Run: `cd dashboard && npm run build`
Expected: typecheck and Vite production build complete successfully.

- [ ] **Step 4: Inspect final worktree diff**

Run: `git status --short && git diff -- dashboard/src/lib/utils.ts dashboard/src/lib/utils.test.ts dashboard/src/pages/ModelsPage.tsx dashboard/src/pages/UsersPage.tsx dashboard/src/pages/ApiKeysPage.tsx dashboard/src/pages/SettingsPage.tsx dashboard/src/pages/EnterprisePage.tsx dashboard/src/pages/logs/LogsDrawer.tsx`
Expected: only the planned dashboard files are changed by this task; pre-existing unrelated changes remain untouched.
