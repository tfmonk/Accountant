# Accountant release automation (stage 1)

The CI workflow runs the existing Lua regression (including locale checks) and
Python layout tests, packages the addon using BigWigs Packager v2 with uploads
disabled, validates the ZIP, and makes it available as an Actions artifact.
The release candidate workflow applies the same checks to a deliberately
created stable version tag. It does NOT create a GitHub release or publish to
CurseForge or Wago.

## Validation and local testing

Run from the repository root:

```sh
lua5.4 tests/regressions.lua
python3 tests/layout.py
python3 tests/release_package.py
```

An annotated tag must match the addon version in Accountant.toc and a version
heading in ChangeLog.md. The Retail Interface field is independent; it must
describe the supported client, not match the addon version. Use the same
version number convention used for 12.0.0, with three numeric components.

The pinned packager runs with `-d -l` (no uploads or external localization
replacement). It retains the bundled libraries; there is no nolib package.
The existing ChangeLog.md is retained as the manual changelog (concise
version-specific publishing notes can be added during production setup).
The generated ZIP must have exactly one top-level Accountant folder, include
the expected runtime files, and contain the case-correct TOC and XML file
references. Development files including .vscode, tests and .github are excluded.

Download the versioned Accountant-*.zip artifact from an Actions run. It is
uploaded directly (without a second ZIP wrapper) and contains Accountant/.
Extract it once into a separate
test installation's Interface/AddOns directory, back up SavedVariables and
test in Retail using tests/README.md. Simulations do not replace live testing.

## Future production enablement (not enabled)

After reviewing the dry-run artifact in-game:
- Configure a protected release environment, restrict release tags to
  authorized maintainers, and require maintainer approval before publishing.
- Set environment secrets in GitHub Actions: CF_API_TOKEN (CurseForge)
  and WAGO_API_TOKEN (Wago). The built-in GITHUB_TOKEN can be passed as
  GH_API_TOKEN, with contents: write scoped to the publishing job only.
  Never put credentials in the repository or chat.
- Use the existing TOC IDs (CurseForge 17648, Wago RBKpWq6E).
- Validate the exact distribution archive and ensure the version is not already
  published to each target. Handle partial failures with destination-specific
  recovery rather than re-publishing successful uploads.
- Document platform verification and rollback before enabling the publishing job.
  A faulty release should normally be corrected with a new addon version;
  do not move an existing published tag or overwrite a released artifact.

Do not create a test tag matching a real future release unless instructed.
Existing 12.0.0 release and tags remain untouched. See issue #68 and #69.
