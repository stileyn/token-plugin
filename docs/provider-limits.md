# Explicit API account limits

Kimi Code and Command Code connections are separate, explicit choices in Settings. Both are
independent of local history and usage reports. Ordinary builds start with no API connection,
no provider request and no credential lookup. Entered keys are used only for the selected
provider and region, with no OAuth, browser, client-credential, region or authentication
fallback. No model request is made to measure eligibility or usage.

Limits and account usage reports have separate default-off choices per verified connection.
Report collection is unavailable in this build: enabling a report choice stores only that
choice and starts no request or report cache. Settings and All devices state that
capability explicitly. Hiding preserves both choices and pauses quota work; withdrawal,
authentication failure or removal clears both choices. Limit consent never authorizes a
report and report consent never authorizes a quota check.

API-key compatibility with the managed Kimi toolkit is not established by these synthetic
checks. Live provider support, real credential storage and physical Settings accessibility
remain unverified. The app offers the provider's own usage surface when automatic access is
unavailable.

## Kimi Code

Choose Kimi Code China or Kimi Code International explicitly. A connection requires a
nonblank user identity and exactly one active, unambiguous personal or business workspace,
verified before and after the reading. The selected regional service receives the entered key
for identity and supplied quota readings. Conflicting, duplicate, disabled or changed identity
evidence withdraws the reading rather than selecting another account or region.

Only supplied windows appear. Eligible current plans can provide a rolling five-hour window
and the shared membership monthly pool; supported legacy plans can also provide a weekly
window. A missing field is unknown, not zero, and does not prove that a window was withdrawn.
A Code share is a breakdown of Monthly, never an additional meter. Kimi Go has no coding quota
and is unrelated to either OpenCode Go or Command Code Go.

Use the selected Kimi Code Console or `/usage` for manual recovery. A Kimi Open Platform key
is a different product and is not tried as a fallback.

## Command Code through OpenCode

This connection reads Command Code account and organization proof, then the scoped
subscription and included-credit responses on `api.commandcode.ai`. It does not use the local
OpenCode history database for account values and does not require a separate Command Code CLI
or a model request.

A verified current GOAT subscription has one Command Code group with Session (5h), Weekly and
Monthly reset information. Rolling usage and caps are interpreted independently per window.
Unknown or malformed usage is unavailable rather than zero, while a valid peer and verified
reset remain visible. A missing timing value never invents a reset date. Extra purchased
credit and local tokens never increase an included allowance.

Monthly usage requires verified same-cycle semantics. The current public evidence does not
establish that derivation, so Monthly can show a verified billing-period reset with usage
unavailable. The app does not query an additional summary merely to calculate an unverified
percentage.

Command Code Go is a Command Code plan without supported Provider API access here. It is not
OpenCode Go. A verified active Command Code Go plan can confirm that Provider API windows are
ineligible; a null, failed or contradictory response cannot. Check Command Code Studio for
unsupported, organization-specific, billing or plan recovery.

OpenCode Go remains the separate native-client integration documented in
[Local CLI account limits](cli-limits.md). Its rolling, weekly and monthly Go meters do not
prove Command Code membership or contribute Command Code values.

## Optional saved keys

A key entered in Settings is volatile by default. Save is a separate action available only
after the current connection has been verified. Saving uses one app-owned, provider- and
region-scoped, nonsynchronizing generic-password item in the macOS data-protection keychain,
with interaction disallowed. No secret is placed in preferences, diagnostics, accessibility
labels or saved metadata. The ad hoc local build can lack the required storage entitlement;
in that case Save reports storage unavailable and the in-memory connection remains usable.

Use saved key explicitly retrieves that exact item into a fresh verification. Startup performs
no lookup, connection or refresh. Forget works while disconnected, removes only the matching
app-owned item and leaves an eligible in-memory session usable. A failed deletion remains
visible and retryable. Disconnect or replacement removes the session's pinned saved copy;
Disable does not.

The saved item has an independent per-creation identity so interrupted work cannot overwrite,
select or delete another item with the same UUID. Cleanup-only entries cannot supply a key.
Only one Save is pending at a time, and cancellation, replacement or a stale generation cannot
publish or promote its late result. Tests use synthetic stores and responses only; no real
Keychain operation is performed by the test suite.
