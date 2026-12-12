# W1 Auth diagnostics — offline candidate (07/12/2026)

The owner authorized offline diagnosis only. No Auth retry, fixture writes,
Storage, new run ID/key/date, or app gate activation is authorized here.
The consumed W1 wrapper, approved manifest, runtime, claim, result and original
tests stay byte-identical. This candidate is not connected to a live runner.

## Finding and limit

Frozen W1 checks only raw `code == "invalid_credentials"`. Supabase's initial
HTTPError format uses a numeric `code` and a separate `error_code`; a newer
format uses a string `code`. Both formats are handled by current upstream code.
The frozen request has no explicit Auth API version header. Synthetic initial
format reproduces the old generic HTTP result exactly.

This proves a diagnostic coverage gap, not why the real A login failed.
The real error body was discarded. Neither that body nor the exact deployed Auth
version can be reconstructed from HTTP400 alone. The original result stays HTTP.
Even a future server `invalid_credentials` code does not distinguish wrong email,
wrong password, missing password identity, unsupported grant, or hook rejection.
No credential normalization/trimming/substitution/reset is introduced.

Sources inspected 07/12/2026 (public docs, not DEV requests):

- [Auth error codes](https://supabase.com/docs/guides/auth/debugging/error-codes)
- [Upstream response-version handling](https://github.com/supabase/auth/blob/master/internal/api/errors.go)
- [Raw HTTPError and OAuthError fields](https://github.com/supabase/auth/blob/master/internal/api/apierrors/apierrors.go)
- [Password grant and rejection paths](https://github.com/supabase/auth/blob/master/internal/api/token.go)
- [Changelog](https://supabase.com/changelog): no dependency/API version change made.

## Candidate behavior

`w1_auth_diagnostics.py` supports initial `error_code`, modern string `code`,
and OAuth `error`. It emits only fixed allowlisted enums and HTTP status, with
fixed body/source/classification enums. Never message/msg/error_description,
body/hash/length, unknown code, tokens, email, password, IDs from returned bodies,
headers or exception text. Conflicts, status mismatch, unsupported types, unknown
codes and missing codes stay ambiguous. Limits:16KiB UTF8 body, JSON object only,
duplicate keys/NaN rejected, nesting depth16. No message matching.

`observe_synthetic_run` tests this classifier as an additive observer around
the frozen Engine. It preserves the original outcome/stop/cleanup/trace behavior.
It requires a synthetic transport, empty external scratch directory, and refuses
m3-w1-live/m3-r0-live directories before IO. Its result remains SYNTHETIC_NOT_LIVE_W1.
No live/client/child factory, credentials prompt, refresh, retry, header change,
new request or success finalization is added. CLI accepts only optional --check.
An authorized future runner would need explicit adoption and review of this
additive diagnostic contract; this file does not authorize or implement a live retry.

## Offline validation

Run from the verified repository:

```powershell
C:\Python314\python.exe -B tools/progress_runtime/w1_auth_diagnostics.py --check
C:\Python314\python.exe -B tools/progress_runtime/run_w1_offline_checks.py
```

The suite runs the existing70 R0/W1 tests and18 candidate tests. Frozen operator
tests model the old locked preparation wrapper; the new harness supplies a
temporary copy with live/start=false and empty start path. This avoids rewriting
the actual consumed wrapper or frozen tests. All real sources/pins are validated
before/after; the source pin loop is not mocked. DNS/socket connect/connect_ex
during tests permit literal loopback only. No DEV Auth/DB access.
Full synthetic73request sequence also passes unchanged; a real loopback HTTP400
regression checks exact password route/content-type/UTF8 JSON, preserves whitespace
and Unicode, sends one request and stops without B/RPC/disposition. No real error
body is retained, and no synthetic outcome is promoted to real W1 PASS.

Frozen null start path with a forged live flag can raise TypeError rather than
a typed scope Stop; the old CLI still returns a sanitized failure before Auth.
The temporary locked fixture uses an empty string, not null. This unrelated
frozen guard behavior is not changed or treated as a live authorization bypass.

