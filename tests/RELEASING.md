# Accountant release automation

CI runs the Lua regression/localisation and Python layout and offline publishing
tests, builds the addon with BigWigs Packager (no uploads), validates the ZIP,
and saves the exact ZIP as a direct Actions artifact. CI runs on PRs and main
only; superseded runs are cancelled. Tag pushes trigger the separate release
candidate workflow, not production publishing.

## One-time configuration (maintainer)

1. In Settings > Environments, create an environment named `accountant-release`.
   Restrict deployment branches to `main` and add the maintainer as a required
   reviewer. For a single maintainer, allow self-review; the protected environment
   must approve the job before it executes. Protect main and stable release tags
   from unauthorized modification. The workflow itself also gates dispatch on
   the repository owner, main branch, and explicit confirmation. Set the
   environment variable `ACCOUNTANT_PUBLISH_ENABLED` to `true` only after
   configuring the protections and confirming you want production enabled.
2. Store `CF_API_TOKEN` and `WAGO_API_TOKEN` as **environment secrets** in
   accountant-release. If currently repository secrets, recreate them there
   and remove the repository-level copies after checking they are present in
   the environment. Do not transmit them in chat, files or logs. GitHub's
   built-in token is scoped to contents: write and actions: read in the publish job.
3. The TOC IDs are CurseForge 17648 and Wago RBKpWq6E. Confirm the API tokens
   authorize these projects. No credentials are supplied to CI or tag dry-runs.

## Before every release

1. Update the addon version in Accountant.toc and the corresponding heading in
   ChangeLog.md. The Retail Interface field is independent of the addon version.
   If the version's changelog section is lengthy, add concise user-facing notes
   under an exact version heading in tests/release-notes.md. The publisher
   extracts only the selected version. Notes over 2500 characters require an
   override; no warnings or content are silently truncated.
2. Run locally:
   ```sh
   lua5.4 tests/regressions.lua
   python3 tests/layout.py
   python3 tests/test_publish_release.py
   python3 tests/release_package.py
   ```
3. Review and merge the PR. On main, create an annotated numeric version tag
   (replace 12.0.1 with the actual next version):
   ```sh
   git tag -a 12.0.1 -m "Release 12.0.1"
   git push origin 12.0.1
   ```
   The release candidate run tests the exact tag, validates that it is on main,
   and produces Accountant-12.0.1.zip. Tagging alone NEVER publishes.
4. Download the successful candidate's ZIP (one extraction into Interface/AddOns).
   Back up SavedVariables, install into a separate test installation, and test
   in Retail using tests/README.md. Verify that tests, .vscode and .github are
   absent, the addon folder is Accountant, and embedded libraries are present.
   Automated tests do not replace live testing.

## Publish only after testing and authorisation

- Open Actions > Publish Accountant release > Run workflow; select main.
- Enter the exact addon version and the numeric run ID from the successful
  Release candidate run URL. Choose all for a first release (or github-only
  to create only the GitHub release). Check the confirmation only after
  testing the ZIP and checking the selected destinations have no release of
  this version, including pending/moderated files.
- Approve the accountant-release environment deployment when GitHub prompts.
- The workflow checks the exact annotated tag, main ancestry, candidate
  workflow identity, success and commit SHA. It downloads the previously
  validated ZIP, checks metadata, preflights exact supported patch mappings
  (fails rather than silently substituting a different patch), and uses that
  same archive and version-specific notes for each destination.
- GitHub release is created first; an existing release prevents new all or
  github-only publication. Nothing overwrites an existing release asset.
  CurseForge and Wago use their documented upload APIs with one POST each;
  response status/file ID is recorded in the workflow summary. Acceptance
  does not guarantee immediate public availability (check moderation/status).

## Recovery: do not press Re-run jobs

An upload timeout, cancellation or error may still have created a remote file.
There is no reliable cross-platform idempotency key in the upload APIs.
No upload is automatically retried; workflow reruns are blocked.

- Check GitHub, CurseForge and Wago author dashboards, including pending files.
  If an upload succeeded, do NOT retry it.
- If GitHub release creation failed, inspect for drafts or a partial release.
  Resolve manually without overwriting existing assets. If no release exists
  anywhere, a new all/github-only dispatch may use the same candidate run.
- If GitHub succeeded but CurseForge or Wago did not, confirm the specific
  destination is missing the version, dispatch a new run with only that
  destination, and approve it. The recovery job requires an existing stable
  GitHub release and uses its canonical ZIP (no rebuild, no other uploads).
  Do not choose all again. If the previous request outcome is ambiguous,
  stop until the dashboard or platform support confirms it was not accepted.
- For a faulty published release, prepare a new version rather than moving
  or replacing an existing tag or asset. Remove/disable distribution through
  the relevant author dashboard only with maintainer approval.

The first live release requires an intentional dispatch; no production upload
has been exercised in CI. Wago's public game-version endpoint does not validate
the token's project permissions, so verify that at the first authorised upload.
See issues #68 and #69.
