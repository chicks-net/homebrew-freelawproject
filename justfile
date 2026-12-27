# project justfile

import? '.just/template-sync.just'
import? '.just/repo-toml.just'
import? '.just/copilot.just'
import? '.just/claude.just'
import? '.just/compliance.just'
import? '.just/gh-process.just'
import? '.just/pr-hook.just'
import? '.just/shellcheck.just'
import? '.just/cue-verify.just'
import? '.just/hooks.just'

# list recipes (default works without naming it)
[group('info')]
list:
	just --list

# install x-ray formula from source and test it
[group('brew test')]
test-x-ray:
	#!/usr/bin/env bash
	set -euxo pipefail

	# Tap this repository if not already tapped
	brew tap chicks-net/freelawproject 2>/dev/null || true

	# Copy formula to tap directory (or confirm it exists)
	TAP_DIR="$(brew --repository)/Library/Taps/chicks-net/homebrew-freelawproject"
	mkdir -p "$TAP_DIR/Formula"
	if [ ! -f "$TAP_DIR/Formula/x-ray.rb" ]; then
		cp Formula/x-ray.rb "$TAP_DIR/Formula/"
	elif ! cmp -s Formula/x-ray.rb "$TAP_DIR/Formula/x-ray.rb"; then
		# File exists but differs - overwrite it
		cp -f Formula/x-ray.rb "$TAP_DIR/Formula/"
	fi
	# If file exists and is identical, do nothing (success)

	# Install from source (allow binary wheels for Python packages)
	brew install x-ray

	# Verify the tool exists
	which x-ray

	# Test that the executable wrapper was created
	test -x "$(brew --prefix)/bin/x-ray"

	# Run brew tests
	brew test x-ray
	brew audit --strict x-ray
	brew style x-ray

# install x-ray formula from source and test it (fast - skip audit/style)
[group('brew test')]
test-x-ray-fast:
	#!/usr/bin/env bash
	set -euxo pipefail

	# Tap this repository if not already tapped
	brew tap chicks-net/freelawproject 2>/dev/null || true

	# Copy formula to tap directory (or confirm it exists)
	TAP_DIR="$(brew --repository)/Library/Taps/chicks-net/homebrew-freelawproject"
	mkdir -p "$TAP_DIR/Formula"
	if [ ! -f "$TAP_DIR/Formula/x-ray.rb" ]; then
		cp Formula/x-ray.rb "$TAP_DIR/Formula/"
	elif ! cmp -s Formula/x-ray.rb "$TAP_DIR/Formula/x-ray.rb"; then
		# File exists but differs - overwrite it
		cp -f Formula/x-ray.rb "$TAP_DIR/Formula/"
	fi
	# If file exists and is identical, do nothing (success)

	# Install from source (allow binary wheels for Python packages)
	brew install x-ray

	# Verify the tool exists
	which x-ray

	# Test that the executable wrapper was created
	test -x "$(brew --prefix)/bin/x-ray"

	# Run brew tests (skip audit and style for speed)
	brew test x-ray

# uninstall x-ray formula
[group('brew test')]
uninstall-x-ray:
	#!/usr/bin/env bash
	set -euxo pipefail
	brew uninstall x-ray 2>/dev/null || echo "x-ray not installed"

# update Python resources for x-ray formula
[group('brew maintenance')]
update-x-ray-resources:
	#!/usr/bin/env bash
	set -euxo pipefail

	# Make script executable if not already
	chmod +x scripts/update-x-ray-resources.sh

	echo "Updating Python resources for x-ray formula..."
	./scripts/update-x-ray-resources.sh
	echo "{{GREEN}}Resources updated! Review Formula/x-ray.rb for changes{{NORMAL}}"

# update x-ray formula to latest version
[group('brew maintenance')]
autoupdate-x-ray:
	#!/usr/bin/env bash
	set -euxo pipefail

	# Make script executable if not already
	chmod +x scripts/update-x-ray.sh

	# Run the update script (no args = latest version)
	./scripts/update-x-ray.sh

	echo ""
	echo "{{GREEN}}Update complete!{{NORMAL}}"
	echo "Next steps:"
	echo "  1. Review changes: git diff Formula/x-ray.rb"
	echo "  2. Test formula: just test-x-ray"
	echo "  3. Create PR: just branch update-x-ray && git add Formula/x-ray.rb && git commit && just pr"

# update x-ray formula to specific version
[group('brew maintenance')]
update-x-ray-to version:
	#!/usr/bin/env bash
	set -euxo pipefail

	# Make script executable if not already
	chmod +x scripts/update-x-ray.sh

	# Run the update script with specified version
	./scripts/update-x-ray.sh "{{ version }}"

	echo ""
	echo "{{GREEN}}Update complete!{{NORMAL}}"
	echo "Next steps:"
	echo "  1. Review changes: git diff Formula/x-ray.rb"
	echo "  2. Test formula: just test-x-ray"
	echo "  3. Create PR: just branch update-x-ray && git add Formula/x-ray.rb && git commit && just pr"

# Verify a release's cosign signature, SLSA provenance, and GitHub attestations (defaults to latest)
# Usage: just verify-release [v0.1.0]
[group('Release')]
[positional-arguments]
verify-release tag="":
	#!/usr/bin/env bash
	set -euo pipefail

	# The tag arrives as an argument instead of being pasted into this
	# script, so a stray quote in it cannot become a command here. With
	# no argument, fall back to the latest release of this repository.
	if [[ -n "${1:-}" ]]; then
		TAG="$1"
	elif ! TAG="$(gh release view --repo chicks-net/homebrew-freelawproject --json tagName -q .tagName)"; then
		echo "{{RED}}Error: could not find the latest release of chicks-net/homebrew-freelawproject. Pass a tag: just verify-release v0.1.0{{NORMAL}}"
		exit 1
	fi
	REPO="chicks-net/homebrew-freelawproject"
	BUNDLE="homebrew-freelawproject-${TAG}.tar.gz"
	BASE="https://github.com/${REPO}/releases/download/${TAG}"

	echo "{{BLUE}}Verifying release ${TAG} for ${REPO}...{{NORMAL}}"

	# Check required tools
	for tool in cosign slsa-verifier curl gh; do
		if ! command -v "$tool" >/dev/null 2>&1; then
			echo "{{RED}}Error: '$tool' not found. Install with: brew install $tool{{NORMAL}}"
			exit 1
		fi
	done

	# gh attestation verify needs a signed-in gh
	if ! gh auth status >/dev/null 2>&1; then
		echo "{{RED}}Error: gh is not signed in. Run: gh auth login{{NORMAL}}"
		exit 1
	fi

	WORKDIR="$(mktemp -d)"
	trap 'rm -rf "$WORKDIR"' EXIT
	cd "$WORKDIR"

	echo "{{GREEN}}Downloading assets for ${TAG}...{{NORMAL}}"
	# Use --fail so curl exits non-zero on 4xx/5xx (e.g. 404) instead of
	# silently saving the GitHub "Not Found" error page, which later makes
	# cosign choke with "invalid character 'N' looking for beginning of value".
	for ASSET in "${BUNDLE}" "${BUNDLE}.bundle" "multiple.intoto.jsonl" "checksums.txt"; do
		if ! curl --fail --location --output "${ASSET}" "${BASE}/${ASSET}"; then
			echo "{{RED}}Error: failed to download ${BASE}/${ASSET} (HTTP error)."
			echo "       Release ${TAG} may have no signed assets attached."
			echo "       Check: gh release view ${TAG} --json assets -q '.assets[].name'{{NORMAL}}"
			exit 1
		fi
	done

	echo "{{GREEN}}Verifying cosign keyless signature...{{NORMAL}}"
	# An exact identity, not a regexp: the tag is known, and an unanchored
	# regexp would also accept a tag that merely starts with this one.
	cosign verify-blob \
		--bundle "${BUNDLE}.bundle" \
		--certificate-identity "https://github.com/${REPO}/.github/workflows/release.yml@refs/tags/${TAG}" \
		--certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
		"${BUNDLE}"

	# Both attestation checks cover the bundle and checksums.txt, so the
	# checksum comparison below starts from a file that has been verified.
	# One artifact per call: this long-supported form does not depend on a
	# recent slsa-verifier.
	echo "{{GREEN}}Verifying SLSA build provenance...{{NORMAL}}"
	slsa-verifier verify-artifact \
		--provenance-path multiple.intoto.jsonl \
		--source-uri "github.com/${REPO}" \
		--source-tag "${TAG}" \
		"${BUNDLE}"
	slsa-verifier verify-artifact \
		--provenance-path multiple.intoto.jsonl \
		--source-uri "github.com/${REPO}" \
		--source-tag "${TAG}" \
		checksums.txt

	echo "{{GREEN}}Verifying GitHub-native attestation...{{NORMAL}}"
	# gh attestation verify prints nothing when not attached to a TTY but
	# still exits 0 on success - GH_FORCE_TTY keeps the output visible.
	# --signer-workflow pins the trust boundary to this release workflow,
	# matching the exact-identity cosign check above; without it, any
	# workflow in the repo could have produced the attestation.
	# gh verifies one file per call, so this runs once per subject.
	GH_FORCE_TTY=1 gh attestation verify "${BUNDLE}" \
		--repo "${REPO}" \
		--signer-workflow "${REPO}/.github/workflows/release.yml"
	GH_FORCE_TTY=1 gh attestation verify checksums.txt \
		--repo "${REPO}" \
		--signer-workflow "${REPO}/.github/workflows/release.yml"

	echo "{{GREEN}}Verifying checksums.txt...{{NORMAL}}"
	# checksums.txt was verified against both attestations above; compare
	# the hash it records for the bundle with a freshly computed one. The
	# lookup matches the whole file name rather than a pattern.
	EXPECTED="$(awk -v f="${BUNDLE}" '$2==f{print $1}' checksums.txt)"
	if [[ -z "$EXPECTED" ]]; then
		echo "{{RED}}Error: checksums.txt has no entry for ${BUNDLE}{{NORMAL}}"
		exit 1
	fi
	# sha256sum is GNU coreutils (absent on macOS); fall back to shasum -a 256
	if command -v sha256sum >/dev/null 2>&1; then
		ACTUAL="$(sha256sum "${BUNDLE}" | awk '{print $1}')"
	else
		ACTUAL="$(shasum -a 256 "${BUNDLE}" | awk '{print $1}')"
	fi
	if [[ "$EXPECTED" != "$ACTUAL" ]]; then
		echo "{{RED}}Checksum mismatch: expected $EXPECTED, got $ACTUAL{{NORMAL}}"
		exit 1
	fi

	echo "{{GREEN}}All signature and provenance checks passed for ${TAG}!{{NORMAL}}"
