# Release playbook

How to drive a tag → publish → GitHub-release pipeline that pushes one
package to several language registries at once, and the failure modes you
will hit if you do not. This is a lessons-learned guide written from the
first real release of `wasserstein` (issue #16, release `v0.1.8`); it is
meant to be reused for a **different** package. The reference
implementation is `.github/workflows/release.yml` in this repo.

Read this before you wire up a new multi-registry release. Almost every
"don't" below cost a failed run, a burned version, or a confusing silent
gap in this repo's first attempts.

## The shape of the process

One tag-driven workflow does everything:

```mermaid
flowchart LR
  T[push annotated vX.Y.Z tag] --> V[resolve version from tag]
  V --> B[build artifacts: wheels, FFI libs, CRAN tarball, wasm]
  B --> P[publish to each registry]
  P --> R[create GitHub release + attach all assets]
  SW{{repo variable PUBLISH}} -. gates every publish step .-> P
```

- **One workflow, many targets.** A single `release.yml` publishes to
  crates.io, PyPI, npm, the Julia registry, the CRAN tarball, and the
  GitHub release assets. Do not split publishing across workflows unless
  a target genuinely cannot share the trigger.
- **A master switch.** A repository variable `PUBLISH` gates every live
  publish step; while it is unset or not `true`, each job only dry-runs.
  This lets you validate the entire pipeline end-to-end without burning a
  single version. `gh variable set PUBLISH --body true` flips it;
  `--body false` goes dark again.
- **Tag-driven.** The version comes from the tag (`vX.Y.Z`), so the tag is
  the unit of release. Bumps happen in commits *before* the tag.

## Core principles (learned the hard way)

1. **Dry-run everything first.** Flip `PUBLISH` only after every target has
   succeeded in dry-run mode. The first live run is where trusted-publisher
   configs, index propagation, and registry quirks surface — do not let it
   be the run that also burns your version.

2. **Idempotency is mandatory.** You *will* re-run. Every publish target
   must skip or tolerate a version the registry already carries or has
   staged. See the per-target sections for the exact guards.

3. **A re-run uses the ORIGINAL workflow file**, not the latest one on the
   default branch (GitHub staff, [community discussion #27083](https://github.com/orgs/community/discussions/27083)).
   If you fix the workflow and re-run the old run, the fix is *not*
   picked up. **Workflow fixes require a new tag/run.**

4. **Re-running failed jobs also re-evaluates skipped downstream jobs.**
   If a build leg fails and a downstream publish/release job was skipped,
   `gh run rerun --failed` will re-run the failed leg *and* run the skipped
   jobs once their `needs` are satisfied. This is how a partially-failed
   release can be completed without a new version.

5. **Tags are effectively immutable once published.** Two traps:
   - A tag can become **protected against force-updates**
     (`GH013: Cannot update this protected ref`), so you cannot move it.
   - **Deleting a tag does not always let you re-create it** ("creations
     being restricted").
   Cut a *new* version tag rather than trying to move or re-create an old
   one. Orphaned tags left behind by abandoned attempts are harmless.

6. **A green job is not proof — spot-check the install.** After the run,
   actually `cargo add`, `pip install`, `npm install`, and (later)
   `Pkg.add`, and run the reference example. Several real gaps (a missing
   npm entry point, a missing arm64 wheel) were invisible in the job
   conclusions and only showed up on a real install.

## Per-target dos and don'ts

### crates.io

- ✅ **Check the index before publishing.** `GET
  https://crates.io/api/v1/crates/<name>/<version>` (send a `User-Agent`
  header — crates.io rejects requests without one) and skip if the version
  is already there. This makes re-runs green instead of failing.
- ❌ **Never re-publish the same version.** It fails with
  `duplicate_version_error` ("crate version `X` is already uploaded").
- ✅ **Wait for index propagation between dependent crates.** If
  `foo-ffi` depends on `foo`, poll the index for `foo` before publishing
  `foo-ffi`; the index lags the upload by seconds to minutes.
- ✅ **Use trusted publishing (OIDC)** via
  `rust-lang/crates-io-auth-action@v1`, and **gate the auth step on the
  `PUBLISH` switch** — minting fails until the trusted-publisher config
  exists on crates.io, so an ungated step fails every dry-run.
- ❌ **Do not guess the category.** A category that does not exist (we tried
  `distance`) is rejected by the API. Verify against the real category list
  (we used `mathematics`).

### PyPI

- ✅ **`skip-existing: true`** on `pypa/gh-action-pypi-publish@release/v1`.
  Re-runs otherwise fail with `HTTPError: 400` / "File already exists".
- ✅ **Build abi3 wheels**, one per platform, with maturin
  (`--release --out dist`). One abi3 wheel covers all CPython versions.
- ❌ **Do not build the macOS arm64 wheel on a native arm64 runner.** The
  hosted macOS arm64 pool is capacity-constrained: legs queue 10–15 min and
  GitHub cancels them **unacquired**, which fails the whole run (run
  `50155151354`). **Cross-compile on the x86_64 macOS runner instead**
  (`rustup target add aarch64-apple-darwin` + maturin
  `--target aarch64-apple-darwin`); the macOS SDK is universal, so one x64
  runner produces both macOS wheels and no arm64 runner is ever needed.
- ✅ **Make the release job wait for every artifact producer**
  (`needs: [all build jobs]`). Otherwise the release job starts while
  wheels/tarballs are still uploading and silently misses them (release
  `v0.1.6` shipped 3 of 4 wheels and no CRAN tarball — the CRAN job
  finished one second after the release job).
- ❌ **Do not use a multi-line `pattern` in `actions/download-artifact`.**
  Newlines are part of the glob, so a multi-line pattern matches *nothing*.
  Use one download step per pattern.

### npm

- ✅ **Use Node ≥ 24** (`actions/setup-node` with `node-version: 24`).
  Trusted publishing needs npm ≥ 11.15.0; the runner's older npm fails with
  `ENEEDAUTH`. Node 24 ships a compatible npm.
- ✅ **Stage, then approve by hand.** `npm stage publish --provenance`
  stages the version and defers the 2FA proof-of-presence to a maintainer:
  `npm stage approve <stage-id>` (or the npmjs.com "Staged Packages" tab).
  Until approved, the version is invisible in the public registry. List
  staged versions with `npm stage list`.
- ❌ **Do not re-stage the same version.** npm returns
  `E409 — Cannot stage previously published version`. Treat E409 as a
  no-op, not a failure (both the dry-run and the stage step need this
  tolerance, or a re-run after approval goes red).
- ✅ **Give the package an entry point.** `main`, `types`, and an `exports`
  map pointing at the built output. Without them `require()`/`import` fail
  even though the files are published (the published `0.1.0` had no entry
  point, so the documented quickstart did not work). wasm-bindgen's
  `nodejs` target emits CommonJS — point `main` at that file.
- ❌ **Do not be confused by a `0.0.0-stage` version** in the registry —
  it is benign first-publish placeholder behavior, not a mistake.

### Julia (JuliaRegistries/General)

- ✅ **Trigger from a COMMIT comment, not a pull request.**
  `@JuliaRegistrator register` on the tagged commit. This Registrator is
  configured to ignore PR comments ("Comments on pull requests will not
  trigger Registrator, as it is disabled"). Creating a commit comment needs
  only the `contents` permission the workflow token already carries — no
  branch push required.
- ✅ **Add `subdir=` for a subdirectory package.**
  `@JuliaRegistrator register subdir=path/to/package`. Without it
  Registrator looks for `(Julia)Project.toml` at the repo root and fails
  with "File (Julia)Project.toml not found".
- ✅ **Put an OSI license in the package's top-level folder.** The
  AutoMerge guidelines require an OSI-approved license in the package
  directory; a repo-root license is **not** seen for a subdirectory
  package. (We hit "No license detected" until `bindings/julia/LICENSE`
  was added.)
- ❌ **Do not expect instant registration.** The registration PR is opened
  against **JuliaRegistries/General** (not your repo — look there, not in
  your own pulls), and **new packages carry a 3-day waiting period** before
  the bot merges. `Pkg.add` works only after the merge.
- ✅ **The AutoMerge bot satisfies `REVIEW_REQUIRED` by itself** when the
  guidelines pass; you do not need a human reviewer. All package +
  AutoMerge checks green + MERGEABLE means it is waiting on the bot's
  periodic pass.
- ℹ️ **The native library is a JLL dependency.** `Wasserstein.jl` links
  `wasserstein_ffi_jll` (Yggdrasil recipe `W/wasserstein_ffi`, ADR-0007).
  A release that changes `wasserstein-ffi` needs the Yggdrasil recipe updated
  and merged first (the JLL then auto-registers in General), and the
  re-registration trigger only then picks up the new library.
- ❌ **Do not trigger while a dependency JLL is unregistered.** If the
  package's `Project.toml` names a JLL that is not yet in General,
  `@JuliaRegistrator register` hard-errors ("Package 'wasserstein_ffi_jll'
  with UUID: 583dfafc-… not found in registry or stdlib") and leaves the
  registration PR untouched. Check first
  (`gh api repos/JuliaRegistries/General/contents/jll/W/<name>` **and** the
  bare `W/<name>` path; 404 = not registered), then fire.
- ✅ **Re-triggering is an in-place fix, not a new version.** Same package +
  same version + an open registration PR → Registrator updates the PR in
  place: no new PR, no version bump, no version consumed. This is the
  recovery path for a dependency-blocked registration — fire once the JLL
  lands. The trigger reads the branch tip at fire time, so fixes landed
  between attempts are picked up automatically; fire on the branch, never a
  pinned SHA.
- ✅ **Plan the JLL chain as two sequential publications.** Measured
  2026-12-21 against JuliaPackaging/Yggdrasil (606 merged + 98 closed
  new-package PRs):
  1. **Yggdrasil recipe PR** → human review → merge. Median ~1 day overall,
     but that is dominated by repeat contributors; first-time/outside
     authors: median ~1 week, p75 ~3 weeks. ~14% of new-package PRs close
     without merging, and formal changes-requested reviews are rare (~3%):
     most closures are consensual (superseded, duplicate, author withdrew,
     stale). First-time authors fail at ~3× the maintainer rate —
     responding to every review comment is the lever.
  2. **JLL registration in General** → after the merge, the Registrator bot
     auto-opens the JLL PR; JLL PRs skip human review and auto-merge after
     ~15 minutes (unlike regular new packages, which carry the 3-day wait
     and review above). Only then can the package trigger succeed.
- ✅ **Watch for the JLL, then fire — and keep a tag-driven safety net.**
  A background poller that checks General every few minutes and fires the
  package trigger the moment the JLL appears makes the chain hands-off.
  Make it idempotent (if the JLL is already registered at start, fire
  immediately) and resolve the branch tip at fire time. Even if the watcher
  dies, the next `v*` tag re-fires the same trigger via `release.yml`.
- ❌ **Every comment on the registration PR must end with `[noblock]`**
  (AutoMerge convention) or it blocks AutoMerge. A human review comment
  also blocks AutoMerge: a named reviewer must merge manually or withdraw
  the block — plan a human gate into the timeline; the bot cannot
  self-merge past an open review comment.
- ℹ️ **Yggdrasil recipe conventions** (the JLL stage): commit titles
  `[<pkg>] <description>`; pin the source commit explicitly — if the latest
  release tag predates a required fix, pin master without `tag=` to avoid a
  version bump (re-pinning to a tag later costs a JLL patch bump); drop
  header `FileProducts` for strict checklist compliance (C/C++ consumers
  fetch headers from the repo); add `CompilerSupportLibraries_jll` with
  `compat = "1"` when the artifact audit flags `libgcc_s.so.1`; platform
  coverage can start narrow (e.g. Linux-only via `supported_platforms()`)
  and widen later — if the package's `compat = "0.1"` bound already covers
  it, a JLL patch bump suffices. JLL UUIDs are deterministic
  (`jll_specific_uuid5`).

### GitHub release (assets)

- ✅ **Immutable releases: draft → upload → publish.** This repo enables
  immutable releases, which freeze a release at publication. Create it as a
  draft, attach every asset, then publish:
  `gh release create <tag> --draft` → `gh release upload <tag> --clobber
  assets/*` → `gh release edit <tag> --draft=false`.
- ✅ **Always pass `--target "$GITHUB_SHA"` to `gh release create`.** A
  re-run's checkout may not carry the tag ref, and without a resolvable tag
  `gh` silently creates an **untagged** release (URL `/tag/untagged-…`).
- ✅ **Handle a leftover draft.** If a previous attempt died after creating
  the draft, detect it (`.isDraft == true`), attach the assets, and publish
  it — do not skip forever. A *published* release, by contrast, is left
  untouched (immutable releases take no post-publication asset changes).
- ❌ **Do not plan to add an asset after publication.** Immutable releases
  cannot take new assets once published — which is exactly why the release
  job must wait for every artifact producer and why the arm64 wheel must be
  built before the release publishes.
- ✅ **Count the assets.** After the release, list its assets and confirm
  the expected count (wheels, tarball, FFI libs, headers). "Release
  succeeded" did not mean "all assets attached."

### CRAN

- ✅ **Build + check the tarball in CI, submit manually.** `R CMD check`
  runs in the workflow and the tarball is attached to the GitHub release;
  the actual submission is a manual web form (no reliable API). Do not
  promise automated CRAN submission.

## Runner-pool realities

- **macOS arm64 is the flaky one.** Hosted arm64 runners are
  capacity-constrained (long queues, cancelled-unacquired). Do not put a
  required release step on them. Cross-compile instead (see PyPI above).
- **A cancelled job taints its own run's conclusion** even with
  `continue-on-error`, which is why best-effort native legs (if you keep
  any) live in a separate workflow so the main CI conclusion never depends
  on them.
- **Transient infra fails.** DNS hiccups (`Could not resolve host:
  index.crates.io`) and runner flakes happen. Re-run the failed jobs before
  changing anything — most do not reproduce.

## Recovery playbook (when a run fails)

1. **Read the failed job's log.** `gh run view <id> --log-failed` (only
   works once the run has *completed*; the job-log API returns empty
   mid-run). `gh` gotchas: `--jq` requires `--json`; `gh issue close` has
   no `-q`.
2. **Transient infra failure?** Re-run the failed jobs
   (`gh run rerun <id> --failed`). Downstream skipped jobs re-evaluate.
3. **The workflow itself was wrong?** Cut a **new tag** — a re-run uses the
   old workflow file (principle 3).
4. **A version was consumed by a failed run?** Bump that artifact and
   re-tag; registries reject re-uploads of the same version.
5. **A release is missing assets but is already published?** Immutable —
   you cannot add to it. Either delete the release (immutable repos *do*
   allow deleting a published release) and re-cut, or ship the missing
   asset in the next release.

## Pre-flight checklist

Before the first live run of a new package:

- [ ] Name available on every registry (crates.io, PyPI, npm, Julia, CRAN).
- [ ] Trusted-publisher configs exist: crates.io (both crates), PyPI, npm —
      publisher = this repo, workflow = the release workflow.
- [ ] JuliaRegistrator GitHub App installed on the repo (it only reacts to
      comments made *after* install).
- [ ] If the package depends on a JLL: the JLL is registered in General
      (check `jll/W/<name>` and `W/<name>`; 404 = not registered) —
      Registrator hard-errors otherwise.
- [ ] Repo settings: "Allow GitHub Actions to create and approve pull
      requests" on (for the Julia trigger), and the workflow token has
      `contents`, `id-token`, and `pull-requests: write`.
- [ ] `PUBLISH` variable set (`gh variable set PUBLISH --body true`).
- [ ] Every target has passed a **dry-run**.
- [ ] A reference example is known-good, so post-publish spot-checks can
      verify real numbers, not just "it installed."

## References

- `.github/workflows/release.yml` — the reference implementation.
- `docs/adr/0004-independent-per-artifact-versioning.md` — why each
  artifact carries its own version (re-runs bump only what was consumed).
- `docs/adr/0005-hook-and-version-bump-tooling.md` — bumpversion + prek.
- `docs/adr/0007-jll-native-distribution.md` — why the native library ships
  as a JLL, and the Yggdrasil recipe chain.
- `docs/future-works.md` — publishing switch, runner-capacity tradeoffs,
  deferred packaging (CRAN submission, arm64 runtime test).
- `CONTRIBUTING.md` → "Release" — the operator-facing procedure.