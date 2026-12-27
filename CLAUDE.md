# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Purpose

This is a Homebrew tap that provides formulas for installing Free Law Project software. Currently includes:

- **x-ray** - A Python CLI tool for detecting bad redactions in PDF documents (finds text underneath black rectangles that don't actually obscure content)

## Development Workflow

This repo uses `just` (command runner) for all development tasks. The workflow is entirely command-line based using `just` and the GitHub CLI (`gh`).

### Standard development cycle

1. `just branch <name>` - Create a new feature branch (format: `$USER/YYYY-MM-DD-<name>`)
2. Make changes and commit (last commit message becomes PR title)
3. `just pr` - Create PR, push changes, and watch checks (waits 8s for GitHub API)
4. `just merge` - Squash merge PR, delete branch, return to main, and pull latest
5. `just sync` - Return to main branch and pull latest (escape hatch)

### Homebrew formula testing

- `just test-x-ray` - Install x-ray formula from source, run brew tests, audit, and style checks
- `just uninstall-x-ray` - Uninstall the x-ray formula
- `just update-x-ray-resources` - Update Python resource dependencies for the x-ray formula using `brew update-python-resources`

### Additional commands

- `just` or `just list` - Show all available recipes
- `just prweb` - Open current PR in browser
- `just release <version>` - Create a GitHub release with auto-generated notes
- `just verify-release [tag]` - Check a release's cosign signature, SLSA provenance, GitHub attestation and checksums (defaults to the latest release)
- `just compliance_check` - Run custom repo compliance checks
- `just shellcheck` - Run shellcheck on all bash scripts in just recipes
- `just cue-verify` - Validate `.repo.toml` structure and flag configuration against CUE schema

## Homebrew Formula Architecture

### x-ray formula (`Formula/x-ray.rb`)

The x-ray formula is a Python-based Homebrew formula that:

- Depends on `python@3.15`, `pymupdf` and `mupdf` (PyMuPDF for PDF processing)
- Uses Homebrew's `virtualenv_create` to create an isolated Python environment
- Installs Python dependencies as `resource` blocks, regenerated via `just update-x-ray-resources` (the formula's `pypi_packages` stanza names the PyPI package and the exclusions)
- Creates a wrapper script at `bin/x-ray` that:
  - Points to the virtualenv's `xray` executable
  - Sets `PYTHONPATH` to the prebuilt `pymupdf`/`mupdf` site-packages for the venv's Python (`python3.15`)
  - Allows the tool to use Homebrew's pre-built PyMuPDF instead of building from source

### Key formula concepts

- **Resources** - Python package dependencies are declared as `resource` blocks with URLs and SHA256 hashes
- **Virtualenv** - The formula creates an isolated Python environment to avoid conflicts
- **write_env_script** - Creates a wrapper that sets environment variables before running the tool
- **test block** - Mirrors the wrapper's `PYTHONPATH` for the import test, then runs the `bin/x-ray` wrapper end-to-end on a minimal PDF

## Testing Formulas Locally

The `just test-x-ray` recipe:

1. Taps this repository to `$(brew --repository)/Library/Taps/chicks-net/homebrew-freelawproject`
2. Copies `Formula/x-ray.rb` to the tap directory (overwrites if different)
3. Runs `brew install x-ray` to install from source
4. Verifies the executable exists at `$(brew --prefix)/bin/x-ray`
5. Runs `brew test x-ray` to execute the formula's test block
6. Runs `brew audit --strict x-ray` to check for formula issues
7. Runs `brew style x-ray` to check Ruby style compliance

## Ruby Coverage Harness

`spec/` holds an RSpec suite that loads every formula against a recording
stub of the Homebrew DSL, executing every Ruby line - including all four
os/cpu platform branches via the stub's arch cycling, and the bodies of
`resource` stanzas (see `spec/support/homebrew_dsl_stub.rb`). The stub also
covers the Python venv DSL (`Language::Python::Virtualenv`) that x-ray.rb
uses, and the specs assert the `python@X.Y` linkage that issue #60 broke:
the venv python, the `depends_on` version, and the wrapper's `PYTHONPATH`
site-packages must all name the same Python. CI runs the suite in
`.github/workflows/ruby-tests.yml` and uploads SimpleCov's lcov report
to Codecov with tokenless OIDC auth (posture in `codecov.yml`). It is
execution coverage only; `brew test` remains the source of truth for real
behavior. Local run:

```bash
brew install ruby && bundle install && bundle exec rspec
```

## Repository Configuration

### .repo.toml structure

The `.repo.toml` file configures repository metadata and feature flags:

- `[about]` - Description and license
- `[urls]` - Git SSH and web URLs (currently points to template-repo, should be updated)
- `[flags]` - Feature flags for AI integrations (claude, claude-review, copilot-review)

### CUE validation

The `just cue-verify` recipe validates `.repo.toml` in two stages:

1. **Structure validation** - Uses CUE schema in `docs/repo-toml.cue` to validate TOML structure and types
2. **Flag verification** - Checks that enabled feature flags match actual repository configuration:
   - If `claude` flag is true, requires `.github/workflows/claude.yml` and `claude-code-review.yml`
   - If `claude-review` flag is true, requires `claude-code-review.yml` and `.just/gh-process.just`
   - If `copilot-review` flag is true, verifies org has GitHub Copilot via API

## Modular justfile Structure

The main `justfile` imports five modules:

- `.just/compliance.just` - Custom compliance checks for GitHub community standards
- `.just/gh-process.just` - Git/GitHub workflow automation (PR lifecycle)
- `.just/pr-hook.just` - Optional pre-PR hooks for project-specific automation
- `.just/shellcheck.just` - Shellcheck linting for bash scripts in just recipes
- `.just/cue-verify.just` - CUE validation for `.repo.toml`

## GitHub Actions

Fourteen workflows run in this repo. Thirteen of them run on PRs and pushes
to main, and they gate changes most directly:

- **brew-formula-test** - Installs the x-ray formula from source on Ubuntu and macOS, then `brew test`/`audit`/`style`
- **ruby-tests** - Runs the RSpec formula coverage harness and uploads the lcov report to Codecov
- **markdownlint** - Enforces markdown standards using `markdownlint-cli2`
- **checkov** - Security scanning for GitHub Actions workflows
- **actionlint** - Lints GitHub Actions workflow files
- **auto-assign** - Automatically assigns issues/PRs to `chicks-net`
- **cue-verify** - Validates `.repo.toml` structure and flags
- plus claude/claude-code-review, gitleaks, renovate-validate,
  renovate-resources, and scorecards

The fourteenth, **release** (`.github/workflows/release.yml`), runs only when a `v*` tag is pushed. It attaches a signed asset bundle to the release (cosign keyless signature, SLSA provenance, GitHub attestations); see "Important Implementation Notes".

## Important Implementation Notes

- The x-ray formula uses `write_env_script` to create a wrapper that sets `PYTHONPATH` to the prebuilt `pymupdf`/`mupdf` site-packages
- The formula and its wrapper are both named `x-ray` on purpose. Upstream's console script is `xray`, but homebrew-core's `xray` formula is the Xray-core proxy and owns `bin/xray`, so an `xray` wrapper here would collide with it. The formula's `caveats` message explains this to users (agreed with upstream in freelawproject/x-ray#188)
- Python resources are regenerated automatically by the Renovate Resources workflow on Renovate version-bump PRs; run `just update-x-ray-resources` for manual updates
- The venv is built with `python3.15` and must match the Python that homebrew-core builds `pymupdf`/`mupdf` against; the 2026-10 pymupdf python@3.15 migration broke the old python@3.14 venv (see issue #60)
- The test recipe copies the formula to the tap directory before installing to test from the working copy
- All git commands in `.just/gh-process.just` use standard git (no aliases required)
- PR checks poll every 5 seconds for faster feedback
- Release signing is triggered by the tag push from `just release`, so that recipe is unchanged. Releases must be cut through it: the workflow attaches assets to an existing release, so a bare tag push has nothing to attach to. Assets arrive a minute or two after the release is created
- The release bundle is metadata only (`Formula/` and `README.md`), built with `git archive` from the tagged commit so a re-run reproduces it instead of stamping a new timestamp into it; upstream projects publish their own signed source tarballs
- Keep the two provenance paths separate: `actions/attest-build-provenance` feeds `gh attestation verify`, and the SLSA generator job produces `multiple.intoto.jsonl` for `slsa-verifier`
- The SLSA generator reusable workflow must stay pinned by tag (`@v2.1.0`), not SHA. Renovate is disabled for it in `.github/renovate.json`, and `just compliance_check` reports that one line as unpinned. With no automated bumps, check for new generator releases by hand once in a while
- `just verify-release [tag]` checks a release's cosign signature (exact identity, not a regexp), SLSA provenance, GitHub attestation and `checksums.txt`; `checksums.txt` is verified against both attestations before its hash is compared; verification steps for users are in `.github/SECURITY.md`
