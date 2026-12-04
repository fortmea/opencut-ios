# 05 Release (cycle 2026-12-05)

Merged `integration-2026-12-05` into `main` and pushed with the `fortmea` GitHub account. Released as **v0.4.0** at the owner's request: unsigned
Release IPA built locally (1.7 MB, no signature/profile/extensions, warnings-free), Release workflow disabled while
creating the tag and GitHub release, re-enabled afterwards (same procedure as 0.3.0). CI on d054b55 passed (test + ipa).

Docs: guide text and in-app help updated by each squad; screenshots and videos regenerated with `scripts/docs-media.sh`.

Pending (owner / device): the device-only unknowns listed in `03-dev-A..F.md`; the CI flake fix (squad A) is a retry
with growing waits, the real cause was not reproduced locally.
