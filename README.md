# Deep link contract: one behaviour, two native implementations

Technical exercise for the Senior Mobile QA Engineer (Platform / SDK) assignment.

The full approach (test strategy, CI/CD and release validation, investigation scenario, first priorities) is in
**[docs/submission.md](docs/submission.md)**. This repository holds the automation example from section 2 of that document.

## What it shows

A small deep link router for a mobile SDK, written natively for iOS (Swift) and Android (Java). Both implementations
run the **same scenario file**, `contract/deeplink-scenarios.json`. If the two platforms return different results for
the same link, one of the two suites fails and names the scenario.

An iOS module integration test (`LoginRoutingIntegrationTests`) wires the router to a small session module
(`DemoAuth`) and checks the login timing: an early login callback must not open the transfer screen, the session
update must resume the link once, and a repeated callback must not reopen it. A regression test on each platform
(`authenticatedLinkReplacesPendingTarget`) checks that a valid link opened after login clears an older pending link,
so a late login callback cannot reopen it.

The router decides what should happen with an incoming link:

| Check (in this order) | Result when it fails |
|---|---|
| Scheme is `https` and host is `bank.example` (not percent-encoded) | `reject`, `untrusted_source` |
| Path is `/transfer` | `reject`, `unsupported_route` |
| `recipient` parameter is present and not empty | `reject`, `missing_parameter` |
| `recipient` has valid percent-encoding and valid UTF-8 | `reject`, `invalid_parameter` |
| User is logged in (asked through `AuthStateProvider`) | `require_login`: the transfer target is kept as pending and returned once after login |

When every check passes, the result is `navigate` to the transfer route with the recipient. An untrusted link never
reaches the authentication check.

## Run it

Requirements: Swift 5.9+ (Xcode 15 or later) and a JDK 17. Gradle is not needed; the wrapper downloads it.

```bash
# iOS implementation, XCTest (contract + login integration test)
swift test --package-path ios

# Android implementation, JUnit 5
(cd android && ./gradlew test --console=plain)
```

Both suites read the scenario file from `contract/`; there is one copy of it.
GitHub Actions (`.github/workflows/ci.yml`) runs the two suites as separate jobs on every push and pull request to
`main`: Swift on `macos-15`, Java on `ubuntu-24.04`.

## Layout

```
contract/deeplink-scenarios.json          shared behavioural contract (9 scenarios, schemaVersion 1)
ios/Sources/DeepLinkRouter/               Swift router and AuthStateProvider protocol
ios/Sources/DemoAuth/                     small session module used by the integration test
ios/Tests/DeepLinkRouterTests/            XCTest runner for the shared scenarios, login integration test
android/src/main/java/.../deeplink/       Java router, AuthStateProvider and RoutingResult
android/src/test/java/.../contract/       JUnit 5 parameterized runner for the shared scenarios
.github/workflows/ci.yml                  PR and push pipeline
docs/submission.md                        approach document
```

## The contract

Each scenario has a URL, the login state and the expected result. The cold start scenario also has
`expectedAfterLogin`.

Rules both runners apply:

- **Schema version.** A runner stops if `schemaVersion` is not the version it supports (currently 1). A breaking change
  to the file format raises the version, and both runners are updated in the same change.
- **Whole-result comparison.** The full result is compared, so a field that is absent from `expected` must also be
  absent from the result. An unexpected extra `target` on a rejected link fails the test.
- **Pending link lifecycle.** For a link that needs login, an early `completeLogin()` call returns nothing, the call
  after a successful login returns the transfer target, and a repeated call returns nothing again. The target is
  used once.

The nine scenarios: authenticated transfer, link before login (cold start), unsupported route, missing recipient,
untrusted host, a percent-encoded host (`bank%2Eexample`, rejected as `untrusted_source`), a percent-encoded recipient (`%31%32%33` must arrive as `123`), and two malformed recipients
(`%E0%A4`, invalid UTF-8, and `%ZZ`, an invalid escape) that must be rejected with `invalid_parameter`.

## Design choices

- **Shared expectations, native code.** The behaviour is shared and the implementation is not. Each platform keeps
  its own idiomatic code, and the contract keeps them aligned. This targets the "behaviour is not always consistent
  between iOS and Android" problem without a cross-platform UI suite.
- **Auth through an interface.** The router asks an `AuthStateProvider` instead of reading a session directly. The
  contract tests use a fake; the integration test plugs in `DemoAuth` behind the same interface, so the module
  boundary between deep linking and authentication is visible and testable.
- **The parity scenarios are deliberate.** Both routers split the raw query themselves and decode the recipient
  strictly: Swift with `removingPercentEncoding`, Java with a UTF-8 decoder that reports malformed input. A literal `+`
  stays a `+` on both platforms. Removing the decode step in Java fails three scenarios: the percent-encoded recipient
  and both malformed recipients.
- **Two real differences, now locked in by the contract.** A review probe with malformed recipients showed that the
  first implementations disagreed: for `%E0%A4`, iOS rejected the link while Android navigated with a broken recipient
  (`�`); for `%ZZ`, iOS navigated with the raw text `%ZZ` while Android rejected the link as `untrusted_source`. Both
  cases are now in the contract with `reject` and `invalid_parameter`, and both routers were fixed.
- **Validate before auth.** Host, route and parameter are checked before the login state, so an untrusted link is
  never stored as pending.
- **Strings for `action` and `error`.** They keep the result model simple and map one-to-one to the JSON file. An
  enum could keep the same readable values (such as `"require_login"`); the cost of strings is that a typo is caught by
  the contract test instead of the compiler.
- **Java for the Android side.** I wrote the example in the language I know best, so it stays small and I can explain
  every line. If the team uses Kotlin, the same JSON contract can be reused by a Kotlin runner.

## Assumptions

- Only verified HTTPS links on one host (`bank.example`) and one protected route (`/transfer`) are in scope.
- The app layer shows the fallback screen for a rejected link and logs security events; the router only returns the
  decision and the error code.
- Opening a link never starts a transfer. The router only decides where to navigate.

## Known limitations

- **Host-level runs.** The Swift suite runs on macOS, not on an iOS Simulator, and the Java suite runs on the JVM,
  not on an Android device or emulator. OS link delivery (Universal Links, App Links), domain association and app
  lifecycle (cold and warm start) are not exercised here.
- **Not thread-safe.** The router holds one pending target in memory and assumes callers serialize access. In an app
  it would run on the main actor (iOS) or the main thread (Android).
- **Strict path match.** `/transfer/` (trailing slash) and other path variants are rejected on both platforms.
- **Port and user information are accepted.** `https://bank.example:8443/...` and `https://user@bank.example/...`
  are routed on both platforms. They behave the same, but whether a banking link should allow them is a product decision.
- **One pending target.** A second link before login replaces the first, and a valid link opened after login clears it.
  Which link should win is still a product decision.
- **Integration test on iOS only, with a demo session.** `DemoAuth` stands in for a real authentication module, and
  there is no Android counterpart yet.
- The scenario set is small on purpose: it covers the main decision paths, not every URL form.

## With more time

- A cold-start link smoke test with a small iOS test app (and the Android equivalent): with the app closed and the user
  logged out, open the Universal Link (App Link on Android), log in, and check that the transfer screen opens exactly
  once. It needs an associated domain and a reachable AASA file (`assetlinks.json` on Android), so I would run it
  nightly or before a release, not on every PR. Maestro could drive the same flow on both platforms.
- Running the existing Swift suite on an iOS Simulator (`xcodebuild test`) and the Java suite with `android.net.Uri`
  (Robolectric or an emulator). This adds confidence in the platform runtimes and URL parsers, but it does not cover
  link delivery to the app, so it comes after the smoke test. The current Swift and Java jobs stay as the fast PR gate.
- The login integration test on Android, and against the real authentication module instead of `DemoAuth`.
- A parity summary in CI that lists each scenario with its iOS and Android result side by side.
- More scenarios: custom scheme (`bank://`), expired links, the same link delivered twice, recipient format rules,
  host and path normalisation.
- Typed `Action` and `Error` values, and per-scenario reporting in the Swift runner as in the JUnit runner.

## AI use

See "Use of AI-assisted tools" at the end of [docs/submission.md](docs/submission.md).
