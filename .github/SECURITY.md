# Project Security Policy

## Confidential Disclosure

Please email [chicks.net@gmail.com](mailto:chicks.net@gmail.com) with a subject
line like "$REPONAME SECURITY issue: $SUMMARY".  Details on when you experienced
the issue, logs, and other context are appreciated to assist with effective
triaging of your issue.

## Security Updates

End users should expect new releases to include any security updates and there
should be a notification in the release notes.
We may participate in other disclosure programs as circumstances may warrant.

## Known issues

There are no known security vulnerabilities in the software at the time
this was written.

## Security Risks

We are unaware of any security risks particular to this software that you
should be aware of.  Please let us know if we missed anything or forgot to
update this section in too long.

## Verifying releases

Each tagged release ships six assets:

- A metadata-only asset bundle, `homebrew-freelawproject-<tag>.tar.gz`, holding
  the formula files and the README
- A `checksums.txt` file with the bundle's SHA-256 hash
- A cosign keyless signature for the bundle, ending in `.bundle`
- An SBOM, ending in `.sbom.json`
- A second copy of that SBOM named
  `homebrew-freelawproject-release.syft.json`, which the SBOM tool attaches by
  default
- An SLSA provenance attestation, `multiple.intoto.jsonl`

The release workflow also registers GitHub-native artifact attestations, so
`gh attestation verify` works on the assets they cover.

The examples below use `v0.1`, the first release. Swap in the tag you want
to check. You'll need `cosign`, `slsa-verifier` and `gh`
(`brew install cosign slsa-verifier gh`), and `gh` has to be signed in.

### Quick verify with just

The `verify-release` recipe runs the four checks below in one pass. It covers
the bundle and `checksums.txt`, but not the SBOM files, and it cleans up after
itself. It defaults to the latest release of this repository.

```bash
just verify-release
just verify-release v0.1
```

### Verify the asset signature with cosign

```bash
TAG="v0.1"
# -f makes curl fail on a 404 instead of saving GitHub's error page.
curl -fLO "https://github.com/chicks-net/homebrew-freelawproject/releases/download/${TAG}/homebrew-freelawproject-${TAG}.tar.gz"
curl -fLO "https://github.com/chicks-net/homebrew-freelawproject/releases/download/${TAG}/homebrew-freelawproject-${TAG}.tar.gz.bundle"

cosign verify-blob \
  --bundle homebrew-freelawproject-${TAG}.tar.gz.bundle \
  --certificate-identity "https://github.com/chicks-net/homebrew-freelawproject/.github/workflows/release.yml@refs/tags/${TAG}" \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  homebrew-freelawproject-${TAG}.tar.gz
```

### Verify SLSA build provenance

```bash
TAG="v0.1"
curl -fLO "https://github.com/chicks-net/homebrew-freelawproject/releases/download/${TAG}/homebrew-freelawproject-${TAG}.tar.gz"
curl -fLO "https://github.com/chicks-net/homebrew-freelawproject/releases/download/${TAG}/multiple.intoto.jsonl"

slsa-verifier verify-artifact \
  --provenance-path multiple.intoto.jsonl \
  --source-uri github.com/chicks-net/homebrew-freelawproject \
  --source-tag "${TAG}" \
  homebrew-freelawproject-${TAG}.tar.gz
```

### Verify the GitHub-native attestation

```bash
TAG="v0.1"
curl -fLO "https://github.com/chicks-net/homebrew-freelawproject/releases/download/${TAG}/homebrew-freelawproject-${TAG}.tar.gz"

gh attestation verify homebrew-freelawproject-${TAG}.tar.gz \
  --repo chicks-net/homebrew-freelawproject \
  --signer-workflow chicks-net/homebrew-freelawproject/.github/workflows/release.yml
```

The `--signer-workflow` flag pins the trust boundary to the release workflow,
the same identity the cosign check above expects. Without it, any workflow in
this repository could have produced the attestation.

Not every asset gets every check. The cosign signature covers the bundle
only. The SLSA provenance covers the bundle and `checksums.txt`. The GitHub
attestation covers the bundle, `checksums.txt` and the `.sbom.json` file, so
the `gh attestation verify` command above also accepts either of those two
in place of the bundle. `slsa-verifier` checks the signature on the provenance
file itself as well.

The second SBOM copy is not attested in its own right. In `v0.1` it is
byte-identical to the `.sbom.json` file, so `gh attestation verify` passes for
it too, because that check matches files by hash. Nothing else covers it, and
it adds nothing that the `.sbom.json` file does not already have.

Every release carries provenance from two independent paths on purpose: the
SLSA provenance file attached to the release, and the GitHub-native
attestation stored by GitHub. They are issued separately, so check both for
the full picture.

The Release workflow attaches the assets a minute or two after the release
appears, so a download can fail if you check right away. If the assets are
still missing after that, the workflow most likely failed partway through:
re-run the failed jobs from the Actions tab. The upload step overwrites any
assets that were already there.

The signature is produced via keyless signing using GitHub Actions OIDC
identities, so there are no long-lived signing keys to trust or rotate - you
only trust the Sigstore Fulcio certificate chain and the workflow identity
printed above.
