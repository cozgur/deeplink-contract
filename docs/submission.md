# Mobile SDK Quality Engineering

Özgür Çetintaş · Senior Mobile QA Engineer (Platform / SDK)

My approach is to catch defects as early and as low as possible. I would test each behaviour at the lowest level that can reproduce the relevant risk, then use a small set of integration and app tests to verify that the pieces work together. Module teams own checks close to their code. The platform team owns shared contracts and SDK release validation. App teams own adoption checks for their integrations.

The repository shows the core idea working. Both deep link routers, iOS and Android, run one shared scenario file. Reviews that probed them found three cases where they behaved differently (two malformed recipients and a percent-encoded host); all three are now contract scenarios, so the platform that drifts fails its own suite. A module integration test also checks the login timing between a session module and the router.

| Challenge in the brief | My answer | Section |
|---|---|---|
| Module updates affect other modules or apps | Affected module, contract and integration checks on every PR; public API diff; the release candidate is tested in representative consuming apps | 1, 3 |
| iOS and Android behave differently | One shared scenario file run by native XCTest and JUnit runners; it now covers three real differences found in the example | 2 |
| End-to-end tests are slow and unreliable | Test each risk at the lowest level that reproduces it; keep a few device journeys for release; flaky tests get an owner and a review date | 1 |
| Version compatibility is unclear | A small, risk-based compatibility matrix published with each release, based on a stated support window | 3 |
| Integration issues are found late and are hard to trace | Targeted module integration tests; failure output names the scenario, platform and versions; a structured investigation | 2, 3, 4 |

## 1. Test strategy

### Risk tiers and quality gates

I assess **impact** by looking at customer access, security, money movement, data exposure and how many apps or modules depend on the behaviour. I assess **likelihood** using change frequency, dependency and lifecycle complexity, platform differences and previous defects. I revisit the tier when the usage or dependencies of a module change.

| Tier | Example | Coverage and gate |
|---|---|---|
| Very high | Authentication | Exercise positive and negative contracts, session transitions and dependent modules. An authentication behaviour change requires both platform contract suites, affected integration tests and a QA review before merge. Run targeted exploratory checks before release. |
| High | Networking | Cover error mapping, timeouts and recovery with controlled responses. Require affected contract tests and targeted integration checks before merge. |
| High | Deep linking | Cover route validation, authentication and resume behaviour. Deep link PRs must pass the iOS and Android contract tests and the authentication integration tests. Use a small native smoke suite for link delivery and app lifecycle on release candidates. |
| Medium | Telemetry | Validate event names, payloads and failure handling. Require the event contract checks before merge. Reassess the tier for events that handle sensitive data or affect regulatory reporting. |

### Five test levels

| Level | What I would verify |
|---|---|
| Module | An isolated module’s logic, boundaries and error handling. For example, a router rejects an unsupported path and a networking module maps a timeout consistently. |
| Interface and contract | Public inputs, outputs, errors and relevant side effects. Run the same fixtures through both implementations so expected behaviour stays aligned. |
| Module integration | The interaction between real collaborating modules in a controlled environment. For example, verify that authentication and deep linking share the right session state and resume a pending route once. |
| New application | Module wiring and a few critical user journeys. As the first real consumer of the modules, it is our early-warning system. |
| Consuming applications | Upgrade and regression checks in representative existing apps. Cover their own configuration, critical flows and the SDK versions they still support. |

For deep links, I would share route and error expectations across platforms. Native tests would cover platform behaviour such as iOS Universal Link delivery, Android App Link delivery and cold or warm app starts. Maestro can validate selected user journeys on both platforms through a lightweight test app, for example following a link to login and then reaching the intended destination.

| Automate | Keep exploratory |
|---|---|
| Repeatable module logic, error handling and public contracts | New or significantly changed functionality |
| Known high-risk interactions between modules | Unexpected combinations of module behaviour |
| Representative version compatibility and upgrade checks | Device-specific behaviour |
| A small set of stable critical app journeys | Complex lifecycle and interruption combinations |

I automate a scenario when the expected result is clear, the scenario recurs and the value of fast feedback justifies its maintenance cost. If an exploratory session exposes a repeatable, high-impact failure, I add a regression at the lowest level that can reproduce it.

Performance and stability are part of what the SDK promises. Scheduled jobs would track SDK start-up time, memory use and crash-free runs of the sample app for each release candidate, compared with the previous release, so a regression shows up as a trend before it reaches a consuming app.

### Fast feedback and flaky tests

In a previous project, I worked on **a shared video engine used by several mobile apps**. The module-level check ran on real devices on every PR and on merge. A failed PR check blocked the merge. Application-level integration was still manual. For this SDK, I would keep the fast module gate and automate the highest-risk interactions between modules so that app teams find fewer issues during adoption.

I would run affected module and contract checks on PRs, with a target of under 10 minutes for the PR gate, and keep larger device and version matrices in scheduled and release jobs. Fixtures and controlled dependencies keep the fast suites repeatable. A passing retry provides a diagnostic signal. The first failure still needs triage. If a test passes only on retry more than twice in a week, I treat it as flaky: it gets an owner, a tracked cause and a review date. A critical check can leave the blocking suite only when there is agreed replacement coverage or an explicit release decision on the risk.

## 2. Automation example

I chose deep linking because a consumer expects the same route, parameters and errors on iOS and Android. The sample exposes a small router and an `AuthStateProvider` interface on both platforms. A test fake controls the session state. The router validates the URL and returns a routing decision. When login is needed, it stores the validated transfer target and returns it once after the auth provider reports a successful session.

The shared file, [`contract/deeplink-scenarios.json`](../contract/deeplink-scenarios.json), defines nine scenarios. The Swift/XCTest and Java/JUnit runners both check `schemaVersion` before executing the cases. They compare the whole result, including the absence of fields that should be empty.

| Scenario | Expected behaviour |
|---|---|
| Authenticated transfer | Return the transfer route and recipient. |
| Link before login | Return login and keep the transfer target. An early callback returns no result. After login, return the transfer target once. |
| Unsupported route | Reject with `unsupported_route`. |
| Missing recipient | Reject with `missing_parameter`. |
| Untrusted host | Reject with `untrusted_source`. |
| Encoded recipient | Decode `%31%32%33` to `123` on both platforms. |
| Malformed recipient | Reject `%E0%A4` (invalid UTF-8) and `%ZZ` (invalid escape) with `invalid_parameter`. |
| Encoded host | Reject `bank%2Eexample` with `untrusted_source` on both platforms. |

The percent-encoded case targets a real parity risk: a parser that keeps the raw parameter and a parser that decodes it can return different results for the same link. Both routers split the raw query and decode the recipient strictly, and both runners compare the result to the same explicit expectation.

**A review probe found two real differences; the contract now locks them in.** Probing both routers with malformed recipients showed that the first implementations disagreed: for `%E0%A4`, iOS rejected the link while Android navigated to the transfer screen with a broken recipient; for `%ZZ`, iOS navigated with the raw text `%ZZ` while Android rejected it as an untrusted source. I added both cases to the shared contract with one expected result (`reject`, `invalid_parameter`) and fixed both routers. If a later change brings the difference back, the platform that drifts fails its contract run.

**A second review found an ordering bug and one more parity difference.** With the user logged out, link A was stored as pending; after the session opened, link B navigated, but a late login callback still reopened A with its old recipient, on both platforms. A valid link opened while logged in now clears the pending target, and a regression test on each platform (`authenticatedLinkReplacesPendingTarget`) covers that sequence. The same review showed that `https://bank%2Eexample/...` navigated on iOS but was rejected on Android; both now reject a percent-encoded host as `untrusted_source`, and it is the ninth contract scenario.

**Module integration (iOS).** `LoginRoutingIntegrationTests` wires the router to a small session module (`DemoAuth`) instead of the fake. It covers the timing risk named under Risks: a login callback that arrives before the session is updated must not open the transfer screen, the session update must resume the link once, and a repeated callback must not reopen it. Reversing the order inside the session module (notify first, update second) makes the test fail.

```text
for each scenario in the shared fixture:
    auth = FakeAuthStateProvider(scenario.authenticated)
    router = DeepLinkRouter(auth)
    assert router.handle(scenario.url) equals scenario.expected

    if the scenario expects a result after login:
        assert router.completeLogin() returns no result
        auth.isAuthenticated = true
        assert router.completeLogin() equals scenario.expectedAfterLogin

    assert router.completeLogin() returns no result
```

**Verified:** Both suites pass locally and in GitHub Actions. The workflow runs on every push and pull request to `main` (see the Actions tab). Run the Swift suite with `swift test --package-path ios` and the Java suite with `(cd android && ./gradlew test --console=plain)`.

**Scope and trade-offs:** The example runs at host level and exercises the router after it receives a URL. Native device tests would cover OS delivery, domain association and real app lifecycle. The sample holds one pending target in memory and assumes that callers serialize access. For a UI-bound production integration, I would isolate it on the main actor or the platform equivalent. Actions and errors are strings to keep the fixture and result model simple. The suites check their exact values. I would add typed values as the public API grows. Custom schemes, expiry, repeated link delivery and richer parameter rules are follow-up coverage.

## 3. CI/CD and release validation

### Test architecture and CI flow

```mermaid
flowchart LR
    subgraph levels["Five test levels"]
        direction TB
        module["Module"] --> contract["Interface and contract"]
        contract --> integration["Module integration"]
        integration --> newapp["New application"]
        integration --> consumers["Consuming applications"]
    end

    subgraph ci["Repository CI"]
        direction TB
        trigger["Push or PR to main"] --> fixture["Shared JSON fixture"]
        fixture --> swift["Swift / XCTest<br/>contract + login integration"]
        fixture --> java["Java / JUnit"]
        swift --> results["GitHub Actions check results"]
        java --> results
    end

    subgraph release["Proposed platform release gates"]
        direction TB
        merge["Required PR checks"]
        merge --> compatibility["Candidate SDK compatibility"]
        compatibility --> smoke["Native and consumer app smoke"]
        smoke --> decision["Release decision and rollout"]
    end

    levels -.->|Contract test example| ci
    ci -.->|Candidate for a required check| release
```

The five levels describe where each behaviour can be tested. The repository runs both platform contract suites. The proposed release process uses their results alongside affected integration, compatibility and app checks.

**Implemented in this repository:** GitHub Actions runs the Swift and Java contract suites as separate jobs; the Swift job also runs the iOS integration test. The workflow is configured for pushes and PRs targeting `main`. I verified the push run. Required status checks, native smoke runs and release policy enforcement are proposed platform controls.

| Stage | Checks and decision |
|---|---|
| Pull request | Build the changed module, run affected module and contract tests, and exercise impacted high-risk integrations. Make the required jobs block merge. For a deep-link change, require both platform contracts and the auth integration check. |
| Scheduled | Run the wider supported OS and dependency matrix, including slower device and repeated stability checks. Track runtime and flake trends so the PR suite stays fast. |
| Release candidate | Test the exact artifact and resolved dependencies intended for release. Require critical contracts, affected compatibility rows and representative native/consumer smoke tests. Block the release for an unresolved critical failure or an unsupported dependency combination in the candidate. |
| Adoption | Offer the candidate to a representative consumer first. Agree on a known-good SDK version and rollback owner. Expand adoption after checking sign-in, routing and stability signals. |

I would publish a small compatibility matrix as part of the SDK release notes. The SDK and minimum supported versions would come from the team’s support policy; my starting proposal is the last two SDK major versions and the last two to three iOS and Android versions. The examples below show how I would choose cases.

| Compatibility axis | Representative checks |
|---|---|
| iOS and Android behaviour | Run the same fixture on both platforms. Make intended platform differences explicit and verify lifecycle behaviour with native smoke tests on representative supported OS versions. |
| SDK and module dependencies | Verify the candidate SDK against the dependency versions it declares. For changed high-risk pairs, test the supported old and new combinations and capture the resolved versions. |
| SDK and consuming apps | Verify that a representative existing app builds and runs critical flows after switching from a supported prior SDK to the candidate. Include the new application and an existing app with an older integration pattern. |
| Public API | Fail the PR when a module's public API changes in a breaking way without a major version bump. An automated API diff against the last release (for example the Swift API digester, or japicmp for Java) plus semantic versioning makes this visible before consuming apps fail to compile. |
| Shared contract format | Fail fast if a runner encounters an unsupported fixture schema. For a breaking schema change, increment its version and update both runners before merging it. SDK version compatibility also needs the consumer and dependency checks above. |

Expand the matrix when a change has wide impact, a combination is known to be fragile or an app is near a support boundary. The release report should state which combinations were exercised and why.

On failure, the CI summary should show the failing scenario ID, platform, expected and actual output, SDK/module/app and OS versions where relevant, and a link to sanitized diagnostics. The owning team gets the failure with a reproduction command. If it crosses a module boundary, the platform QA owner coordinates a single investigation with both teams.

## 4. Investigation: intermittent iOS failure after a module upgrade

With one shared module changing from **3.4 to 3.5**, Android passing and the issue appearing only when two modules interact on iOS, I would start by treating the affected release combination as unverified. If it affects a critical flow, I would hold that combination and keep the last known-good version available while investigating.

1. **Capture and pin the failing configuration.** Record the app and SDK build, both module versions and transitive dependencies, iOS version, device or simulator, toolchain and exact command. Preserve the first failure, including sanitized logs, stack trace and timestamped module events. Keep the runner and app state constant for the first comparisons.
2. **Reduce to a minimal two-module integration.** Repeatedly compare the known-good 3.4 pair and the 3.5 pair with the other module and environment fixed. Record failures and attempts for each configuration. Then vary one factor at a time: the other module version, iOS environment, or the execution order. Run the isolated modules as controls and keep the Android comparison as a useful reference.
3. **Check the failure at the boundary.** Trace which module emits each event, when initialization completes and which callback or state reaches the consumer. Compare the observed order with the contract. Where the test can control timing, replace fixed waits with condition-based synchronization and try the same path in a minimal app with real module wiring. On iOS, I would also run the reproducer with Thread Sanitizer and the Main Thread Checker, and check whether the two modules link different copies of the same dependency, for example one static copy inside each framework.

| Possible cause | Evidence I would look for |
|---|---|
| Product behaviour | The real two-module integration produces the wrong state, callback order or output with the same environment and dependencies. |
| Dependency compatibility | The failure follows a specific resolved module pair or transitive dependency. A known-good supported pair passes under the same conditions. |
| Test harness | The module events and app state are correct, but the assertion runs too early or the previous test leaves shared state behind. |
| Environment | The same artifact and test behave differently on a clean runner or a specific iOS version or device, with other inputs held constant. |

I would share a short evidence table of the tested combinations with both module owners. Once isolated, I would add a targeted regression at the lowest level that reproduces the failure, document the affected compatibility row and use it in the appropriate gate. Before clearing a held release, rerun the reproducer under the original conditions and validate the fix in a representative consumer.

## 5. Initial priorities

### 1. Map consumers, ownership and critical risks

**Why:** A shared module can affect several apps, and the platform needs to know where a change can break a critical journey. **Questions:** Which modules and versions are used by which apps? What has escaped before, and who owns each boundary? **People:** Platform leads, module owners, app leads and QA engineers. **First outcome:** A small consumer and dependency map with owners, supported versions and the first high-risk journeys to protect.

### 2. Establish one fast, trusted PR gate

**Why:** A targeted cross-platform check gives the teams fast feedback and a shared definition of a failure. **Questions:** Which checks are already stable and fast? Where do platforms disagree, and how are failures currently diagnosed? **People:** iOS and Android module engineers, QA and CI maintainers. **First outcome:** One high-risk shared contract and one targeted module integration check, with clear failure output and agreed ownership.

### 3. Make SDK adoption and release decisions repeatable

**Why:** The release team needs evidence that serious regressions can be caught before a candidate reaches many apps. **Questions:** Which app and OS versions are supported? Which app should adopt first, what will we observe, and who can roll back? **People:** Release engineering, app owners, platform QA and the on-call team. **First outcome:** A risk-based release checklist and compatibility matrix, exercised once against a candidate and a representative consumer.

## Assumptions, risks and trade-offs

**Assumptions**

- From the first call, I understood that the new team has one iOS and one Android developer. I assume two separate native codebases and keep the process light: a few reliable gates rather than heavy infrastructure.
- Module teams test their own modules. The platform team owns the shared contracts and SDK release validation.
- A CI service such as GitHub Actions is available.
- Deep links are verified HTTPS links. Custom schemes are out of scope for now.
- The risk tiers in section 1 and the numbers (PR gate under 10 minutes, flaky threshold, support window) are starting values to confirm with the team.

**Risks**

- **A wrong contract passes on both platforms.** This is the most important one for me: two platforms returning the same result does not prove that the result is right for the product. Contract changes need a review against the expected product behaviour, not only a green build.
- **Fakes can behave differently from real modules.** In the example, the test switches the session from false to true itself. In a real app, the login callback can arrive before the session state is updated. The iOS integration test in section 2 checks one such ordering with a small session module; the real authentication module and the Android side are still open. A native smoke test would check that the OS delivers the link to the app.
- **Host-level tests miss OS behaviour** such as Universal Link and App Link delivery and the app lifecycle. These need native smoke tests on devices.
- **Maintenance load for a small team.** The contract, the compatibility matrix and the CI jobs need a clear owner, or they decay.
- **A growing compatibility matrix slows releases** unless its scope stays tied to risk.
- **Teams bypass gates that are slow or flaky.** The PR gate has to stay fast and trusted.

**Trade-offs in the example**

- **Host-level runs** (macOS and JVM) are fast and stable, but they do not exercise the operating system.
- **Nine scenarios** cover the main decision paths, not every URL form.
- **One pending target:** a second link before login replaces the first, and a valid link opened after login clears it, so a late login callback cannot reopen an older transfer. A real app still needs an explicit product decision on which link wins.
- **Fake authentication** isolates the router in the contract tests. Login timing is covered by one iOS integration test with a demo session module, not yet on Android or with a real auth module.

## Questions for the team

Before implementing the full solution, I would ask:

1. Which modules will be in the first release, and who owns each of them?
2. Do the modules ship with their own versions, or together as one SDK release?
3. What are the minimum supported iOS and Android versions?
4. How long may consuming apps stay on an older SDK version?
5. How much of the existing automation is stable enough to trust as a gate?
6. Is there a real device lab or a cloud device service?
7. Who approves a new SDK release?

## Use of AI-assisted tools

**Where I used them**

- **ChatGPT** helped draft and edit this document. Sections 3, 4 and 5 are largely ChatGPT drafts written from my direction, which I then reviewed and edited. In the code it helped with syntax and error messages.
- **OpenAI Codex** reviewed the finished submission and found the pending-link ordering bug and the percent-encoded host difference described in section 2. I fixed both and added the regression test and contract scenario.
- **Claude Code** set up the build skeleton (folders, Package.swift, Gradle files), asked me questions section by section, reviewed my code, ran mutation spot checks, probed both routers with malformed links in a review (which surfaced the two parity differences in section 2), wrote the README and the assumptions, risks and trade-offs section from my answers, and suggested the sentences on public API checks, performance and stability, and iOS diagnostics tools, plus starting values for the PR gate time, the flaky threshold and the support window, which I agreed with. It also suggested the login-timing integration test, and drafted the opening summary and the table that maps the brief's challenges to the sections. The idea of a shared scenario file with native runners came out of brainstorming with it.

**What I did myself**

- The approach and risk tiers in section 1, based on my own experience with a shared video engine and data-driven payment testing.
- The choice of deep linking, the contract format and the nine scenarios, including the percent-encoding parity case, and the fixes for the differences and the ordering bug that the reviews found.
- The Swift and Java routers, both contract runners and the GitHub Actions workflow, committed step by step.
- The iOS login-timing integration test (`DemoAuth` and `LoginRoutingIntegrationTests`).
- The questions for the team, and the assumptions, risks and trade-offs (including the fake authentication risk).

**How I validated**

- Ran both suites locally and in GitHub Actions.
- Checked that the tests fail for the right reason: breaking the auth check fails the cold start scenario, removing the decode step in Java fails the parity scenario and both malformed-recipient scenarios, and the regression test fails without the pending-target fix.
- Read every sentence of this document before submitting, and changed or removed what I could not explain or what did not match my own experience.
