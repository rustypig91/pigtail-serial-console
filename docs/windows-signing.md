# Windows signing and release rehearsals

The [Release workflow](../.github/workflows/release.yml) accepts two kinds
of tags. Both use the version of the Pigtail package in Cargo and consume
real Certum signatures.

| Tag | Result after signing and verification |
| --- | --- |
| `v-test-<name>` | Upload the assembled Actions artifact and stop |
| Exact `v<major>.<minor>.<patch>` matching Cargo | Publish GitHub release, then request APT reconciliation and deploy Pages |

Other `v*` tags fail validation. PR, main, local and manual branch builds
produce unsigned packages. The [Store workflow](../.github/workflows/store.yml)
skips rehearsal tags and keeps its unsigned MSIX separate for Partner Center.
Immediately before publication, the workflow looks up the production tag
again. A missing tag, changed commit or failed lookup stops publication.
Keep tag protections enabled through publication.

## Configure GitHub before the first rehearsal

1. Under **Settings → Rules → Rulesets**, add an active tag ruleset for
   `v*`. Restrict creation, updates and deletions. Give the release maintainer
   a bypass so they can push new tags. Canvaz uses the repository admin role.
2. Under **Settings → Environments**, create `windows-signing`. Under
   **Deployment branches and tags**, allow only the tag pattern `v*`. Require
   a maintainer review. Canvaz allows the maintainer to approve their own run.
3. Confirm the certificate covers Pigtail and the account permits automated
   signing. Configure the following values in this environment only.

| Name | Kind | Value |
| --- | --- | --- |
| `CERTUM_EMAIL` | Environment secret | SimplySign account email |
| `CERTUM_TOTP_SECRET` | Environment secret | Base32 seed used to generate SimplySign one-time codes |
| `CERTUM_THUMBPRINT` | Environment variable | Signing certificate's SHA-1 fingerprint, 40 hexadecimal characters without separators |

The seed grants unattended access. Keep it out of repository files, logs,
artifacts and shared caches. When renewing, update the fingerprint and
rehearse again. Avoid simultaneous logins with Canvaz on the same account.

## Rehearse a release

1. Choose a reviewed commit containing the workflow and a fresh tag name.
   From that commit, for example, run the following without bumping Cargo.

   ```sh
   git tag v-test-signing-1
   git push origin refs/tags/v-test-signing-1
   ```

2. Open **Actions → Release**. Before approving **windows-signing**, check the
   tag's commit, workflow, signing scripts, dependencies and installer changes.
   Signed rehearsal artifacts can be downloaded by signed-in users of a public
   repository. Only approve code suitable for distribution.
3. After **assemble** succeeds, download **pigtail-release-assets-<run-id>**.
   The Windows payload and bundles artifacts are intermediate files. Confirm
   release, Pages and APT jobs were skipped and no Store workflow ran for the tag.
4. Test publisher, upgrade and uninstall behavior on clean Windows machines.
   Exercise portable, per-user Setup, all-users Setup and MSI upgrades separately
   from the previous release. Confirm MSI remains installer-managed. Rehearsal
   and production packages may have the same version, so use separate machines
   or snapshots for each test.

## How signing works

The [build workflow](../.github/workflows/build.yml) uses locked builds and
skips the shared Rust cache on the release path. Only the normal unsigned
`pigtail.exe` goes from the Windows build to the signing runner.

On that fresh runner, [CertumLogin.java](../scripts/CertumLogin.java) uses
checksum-pinned Jsign 7.7. Only login receives the account secrets. The
[signer](../scripts/sign-windows.ps1) uses a temporary session, SHA-256 and
Certum RFC 3161 timestamps. Missing or expired sessions fail the job.
Processes running as the same user can read the cached bearer token during
packaging. Cleanup removes `RUNNER_TEMP/pigtail-jsign` before upload even on
failure. Deleting a cache cannot revoke a copied token. Keep debug logging off.

[Packaging](../scripts/package-windows.ps1) signs a staged copy once for the
standalone updater, portable ZIP and both installers. It signs the MSI after
WiX embeds the cabinet. [Inno Setup](../crates/pigtail/packaging/windows/pigtail.iss)
calls the same signer for Setup and its uninstaller. Each build uses a fresh
uninstaller cache. The updater keeps its existing filenames and digest checks.

[Verification](../scripts/verify-windows-signatures.ps1) runs without signing
access on a fresh Windows runner. It checks signatures before running Setup or
extracting the MSI and compares the SHA-256 of every packaged app with the
standalone EXE. A fresh Setup installation must place signed `pigtail.exe` and
`unins000.exe` together in the install directory. The per-user uninstall
entry must record that directory under the AppId used by the updater.
The verifier records the SHA-256 of each release asset before running the
installers and checks the staged copies against those hashes before upload.
SignTool warnings, missing timestamps, unexpected signers, mismatched apps and
incomplete or extra input assets block publication. Retry failed jobs after
resolving the cause. Never substitute an unsigned build.

When updating Jsign, review its session cache format, update the version and
SHA-256 together and rerun the fake-session test. WiX and Inno downloads also
have pinned hashes in [install-windows-tools.ps1](../scripts/install-windows-tools.ps1).
