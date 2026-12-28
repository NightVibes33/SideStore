# Populated in-place simulator upgrade regression

This intentionally operates only on a newly created disposable iPhone simulator and a loopback metadata-only fixture. It does not sign in, pair, download, install or refresh any catalog IPA, or read a person's SideStore data. The test runner installs only the actual SideStore simulator application built from the two checked out source revisions. No production source, entitlements, or signing behavior is modified.

- Phase 1: build published release 75ea9febb88748af3208eee8847e3ab754f04346; import 120 local feeds with 120 catalog entries each through the normal Sources UI, save a real favorite and named theme, scroll populated Browse.
- Phase 2: build the current candidate; install in place with the same bundle identifier; explicitly prove preserved disposable container sentinel and use production UI to check favorite, theme, catalog, sorting, identity, relaunch. Local fixtures return HTTP 503; this is a source outage, not an airplane-mode simulation.
- Phase 3: delay fixture responses and exercise normal refresh plus sorting, identity and relaunch. Request log must prove delayed requests occurred.
- The workflow fails if any required XCTest fails/skips, counts fail, a fixture IPA is requested, or actual screenshot checkpoints are missing after successful tests. XCResult bundles, test logs and exported screenshot attachments are retained even on failure, along with real final screens if the simulator launched.

The simulator may not supply app group access or device-specific capabilities. Such a failure is a blocker, not grounds to patch provisioning or falsify state. This does not verify physical iPhone timing, signing, authentication, or device behavior.
