# vinix-ports-server

The server lists packages from the Vinix release feed and redirects package and
signature downloads to their GitHub release assets. [`index.tsv`](../index.tsv)
selects one published tag per package. A release must have both native builds
or one architecture-independent build, each with a detached signature.

## Sign the release feed in GitHub Actions

Run **Build and sign Vinix ports indexes** from `main` and approve the
`release-signing` job. The `vinix-signed-feed` artifact contains the indexes,
detached signatures and package list. Verify its checksums and signatures
against the Vinix release certificate before serving it. The web server only
needs the extracted feed files.

## Build a feed

Build from the repository root with V at
[`98b382c5d2a1ed264d67a7d9da21c6db55a76c7e`](https://github.com/vlang/v/commit/98b382c5d2a1ed264d67a7d9da21c6db55a76c7e).
This is the revision used by the `v-dev` port, which provides
`v=0.5.2+20261124.98b382c`. Ports that need this revision or newer can depend
on `v>=0.5.2+20261124.98b382c`. The feed builder also uses curl, GnuPG, bsdtar
and `repo-add` from pacman 6 or 7.
For larger indexes, set `GH_TOKEN` and install the GitHub CLI to use
authenticated API requests. Package and signature downloads use public URLs.

```sh
v -o /tmp/vinix-ports-server vinix-ports-server
/tmp/vinix-ports-server build index.tsv ports/vinix-keyring/vinix-release.asc \
  "$INDEX_SIGNER" /path/to/new-feed
```

Set `INDEX_SIGNER` to the fingerprint of the index signing key available in the
builder's GnuPG keyring. Run this step in the signing environment. Clients must
trust the index signing key and the package signing key. The build downloads and
verifies both architectures, then writes a signed `vinix.db` and `vinix.files`
for each. Each index embeds the existing package signatures. Use a new output
directory for each build and move the generated directory to the serving host.

## Serve the feed

```sh
/tmp/vinix-ports-server serve /path/to/new-feed
```

The server listens on `127.0.0.1:8080`. Open the root URL for the package list.
For public use, put an HTTPS reverse proxy in front of it. Configure vpac with
the matching architecture path and keep package and database signature checks
enabled.

```text
network-siglevel = ["package", "database"]
repositories = list(sync-repo("vinix", ["https://packages.example.org/x86_64"]))
```

The initial index lists BusyBox. Add the published runtime dependencies before
using this feed for a clean install in a guest.
