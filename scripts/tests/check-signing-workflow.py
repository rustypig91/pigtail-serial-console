"""Check the release workflow's credential boundaries without signing anything."""

import os
from pathlib import Path
import re
import subprocess
import tempfile

import yaml


workflows = Path(__file__).resolve().parents[2] / ".github/workflows"
for name in ("build", "store", "privacy-policy", "release"):
    workflow = yaml.safe_load((workflows / f"{name}.yml").read_text())
    for job in workflow["jobs"].values():
        for item in [job, *job.get("steps", [])]:
            action = item.get("uses", "")
            if action and not action.startswith("./"):
                assert re.fullmatch(r"[^@]+@[a-f0-9]{40}", action), action
            if action.startswith("swatinem/rust-cache@"):
                assert item["if"] == ("github.ref_type != 'tag'" if name == "store"
                                      else "inputs.release_version == ''")
    if name != "release":
        assert all(job.get("environment") != "windows-signing" for job in workflow["jobs"].values())
        assert "secrets.CERTUM_" not in str(workflow)
    if name == "store":
        # PyYAML treats an unquoted on as True.
        assert workflow[True]["push"]["tags"] == ["v*", "!v-test-*"]

release = yaml.safe_load((workflows / "release.yml").read_text())
jobs = release["jobs"]
for name in ("release", "publish-privacy-policy", "publish-apt"):
    assert jobs[name]["if"] == "needs.verify-version.outputs.publish == 'true'"
    assert ("assemble" if name == "release" else "release") in jobs[name]["needs"]
assert "sign-windows" in jobs["assemble"]["needs"]
assert [name for name, job in jobs.items() if "environment" in job] == ["sign-windows"]
assert [name for name, job in jobs.items()
        if job.get("permissions", {}).get("contents") == "write"] == ["release"]

# A release can spend hours waiting for signing approval. Check the live tag
# again immediately before publication, including on a release-only retry.
guard, publish = jobs["release"]["steps"][-2:]
assert "softprops/action-gh-release@" in publish["uses"]
assert publish["with"]["target_commitish"] == "${{ github.sha }}"
with tempfile.TemporaryDirectory() as temp:
    gh = Path(temp) / "gh"
    gh.write_text("""#!/bin/bash
[[ "$*" == "api repos/test/repo/commits/refs/tags/v1.2.3 --jq .sha" ]] || exit 2
[[ -n "$LIVE_SHA" ]] || exit 1
echo "$LIVE_SHA"
""")
    gh.chmod(0o755)
    for live in ("original", "moved", ""):
        result = subprocess.run(
            ["bash", "-eo", "pipefail", "-c", guard["run"]],
            env={**os.environ, "PATH": temp + os.pathsep + os.environ["PATH"],
                 "GITHUB_REPOSITORY": "test/repo", "GITHUB_REF": "refs/tags/v1.2.3",
                 "GITHUB_SHA": "original", "LIVE_SHA": live},
            capture_output=True,
        )
        assert (result.returncode == 0) == (live == "original"), result

job = jobs["sign-windows"]
assert job["environment"] == "windows-signing"
steps = job["steps"]
login = next(step for step in steps if step.get("id") == "login")
assert "CertumLogin.java" in login["run"]
for secret in ("CERTUM_EMAIL", "CERTUM_TOTP_SECRET"):
    assert login["env"][secret] == "${{ secrets." + secret + " }}"
    assert str(release).count("secrets." + secret) == 1

bundle = next(step for step in steps if "-SignScript ./scripts/sign-windows.ps1" in step.get("run", ""))
cleanup = steps[steps.index(bundle) + 1]
assert cleanup["if"] == "always()"
assert steps.index(login) < steps.index(bundle) < steps.index(cleanup)
assert all("upload-artifact" not in step.get("uses", "") for step in steps[:steps.index(cleanup)])

# Exercise the exact cleanup command after a complete or partial login, and
# when an earlier failure prevented creation of the temporary directory.
with tempfile.TemporaryDirectory(prefix="signing tests ") as temp:
    cache = Path(temp) / "pigtail-jsign"
    keep = Path(temp) / "unrelated"
    keep.touch()
    for state in ("complete", "partial", "absent"):
        if state != "absent":
            cache.mkdir()
        if state == "complete":
            (cache / "certumcloud").mkdir()
            (cache / "certumcloud/session.json").write_text("fixture")
        subprocess.run(
            ["pwsh", "-NoProfile", "-NonInteractive", "-Command", cleanup["run"]],
            env={**os.environ, "RUNNER_TEMP": temp},
            check=True,
        )
        assert not cache.exists() and keep.exists()
