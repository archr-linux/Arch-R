# scripts/repo

Tooling for the GitHub-Releases-as-pacman-mirror workflow described in
`docs/release-policy.md`. The end result is a tag like `repo-stable`
on `archr-linux/archr-repo` with the assembled `.pkg.tar.zst` files
and signed metadata.

## gen-pacman-repo

Reads the finished build tree (`build.*-RK3326/install_pkg/<pkg>/`)
that `make docker-RK3326` leaves behind, packs each `<pkg>` directory
into a `<pkg>-<version>-1-aarch64.pkg.tar.zst`, generates the
`.PKGINFO` sidecar that pacman needs, and runs `repo-add` to build
`archr.db` and `archr.files`.

Run after a successful build:

```sh
BUILD_DIR=build.ArchR-RK3326.aarch64-2026.06-devel \
OUT_DIR=/tmp/repo-out \
CHANNEL=dev \
SIGNER=                                          \
    scripts/repo/gen-pacman-repo
```

Then upload:

```sh
gh release create repo-dev                                \
    --repo archr-linux/archr-repo                         \
    --title "ArchR repo dev $(date +%Y%m%d)"              \
    /tmp/repo-out/*
```

## GPG signing

For production releases, set `SIGNER=<fingerprint>` and have the
agent (or a YubiKey-backed agent) ready. `repo-add --sign` will sign
the .db as it walks the package list, and each .pkg.tar.zst gets a
.sig as well.

The master key whose public half is bundled into the `archr-keyring`
package must include `<fingerprint>` either directly or as a signed
subkey, otherwise `pacman-key --populate archr` on the client will
not extend trust to packages signed by it.

## Channels and tag mapping

`archr-update` rewrites `/etc/pacman.d/mirrorlist` based on
`system.cfg "updates.branch"`:

| Channel value | Mirror tag on archr-linux/archr-repo |
|---------------|--------------------------------------|
| `stable` (default) | `repo-stable` |
| `next`        | `repo-next` |
| `dev`         | `repo-dev` |

The promotion workflow (dev -> next -> stable) is documented in
`docs/release-policy.md`.

## Release notes (optional)

`archr-update check --json` shows a release's notes on the launcher's
Updates page when the release carries a `changelog.txt` asset next to
the repo (`repo-<channel>/changelog.txt`). Its first line is the version
the release brings (for example `2.1.2`); the following lines are the
notes, in plain text. Without the asset the page simply has no notes.

## Update without network (gen-offline-update)

`gen-offline-update` writes the bundle a player copies to `roms/update/`
on the card when the console has no network; the console offers it with
`archr-update offline --json` and installs it with
`archr-update update --from <tar>` (the script header documents both).

```sh
scripts/repo/gen-offline-update repo-out-3.0.36-inc \
    /tmp/archr-update-20261113.4.tar \
    image-3.0/pacman-image-db.tar.gz image-3.0.1/pacman-image-db.tar.gz
```

The last arguments are the installed-package dbs of every supported image
(`/usr/share/archr/pacman-image-db.tar.gz` inside each image, or the
`archr-localdb.tar.gz` seed). The bundle carries every package of the repo
db whose version is not the same in all of them, plus the signed db and
`changelog.txt`; the console's pacman checks the db signature as it does
online. Publish it next to the repo as `archr-update.tar`.

## Versions of git-pinned packages

A package.mk whose `PKG_VERSION` is a 40-hex commit (367 of them today:
the libretro cores, the WiFi drivers such as `AIC8800` and `RTL8821CU`,
`archr-launcher`, `retroarch`, ...) cannot use that hash as its pacman
version: `vercmp` orders hashes arbitrarily, so a bump to a hash that
sorts lower was taken for a downgrade and never offered. `pkg-identity`
publishes such a package as

    1:0.git<YYYYMMDD>T<HHMMSS>.<sha7>     e.g. 1:0.git20261104T204530.1018f17

where the date is the UTC committer date, to the second, of the last
first-parent commit that changed its package.mk (and, for
`$(get_pkg_version X)`, X's; for an overlay, the base package.mk it
sources), so every bump sorts higher. Epoch 1 puts it above every bare
hash already installed, so the first release with this scheme offers
each of these packages once. An uncommitted package.mk is dated by its
mtime. `PKG_VERSION` itself is unchanged: source URLs, build directories
and stamps still use the hash. Archive names leave the epoch out (GitHub
rewrites `:` in asset names).

The image's package db (`gen-image-localdb`, run inside the build
container) and the repo (`gen-pacman-repo`, run on the host) must give
the same versions, so both need the full git history of the checkout.
Without it (a source tarball, a shallow clone) they stop with an error.
`ARCHR_PKGVER_ALLOW_NOGIT=1` lets a development build that is never
published go on, with the placeholder date `00000000T000000` and a
warning. `make docker-*` mounts the main clone's `.git` read-only when
building from a git worktree, whose history lives outside the checkout.
`bash scripts/repo/tests/pkg_identity_test.sh` checks the ordering.

`gen-pacman-repo` skips an `install_pkg/` tree that no package.mk builds
any more (a build dir keeps trees of renamed or dropped packages, such as
the old `*-sa` emulators); the packages that replace them carry
`PKG_REPLACES`.

## Small update for one version (gen-offline-delta)

`gen-offline-delta` writes, next to the full bundle, up to three small
files `archr-update-<id>-from-<base>.tar` with only the packages whose
version changed since one exact update, the new update's signed db and a
manifest (`archr-delta.txt`, signed with the repo key) naming the base,
each package's sha256 and the base's packages. `archr-update` installs one
only when the console's installed update id is exactly the base (else
`offline-base`, nothing touched); the script header has the format and
the checks.

```sh
# the policy: the update before, the last update of each of the two
# earlier days; bases whose archr-update cannot read a delta are skipped
scripts/repo/gen-offline-delta --auto repo-out-3.0.207-inc /tmp/deltas \
    repo-out-3.0.*-inc
```

Each delta goes to the `offline` release with the full file:
`npm run updates:add -- <full.tar> /tmp/deltas/*.tar` in archr-website
lists it under its update as "only for consoles on version <base>".
