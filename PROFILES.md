# Default Vinix release inputs

[profiles.tsv](profiles.tsv) lists direct Alpine v3.21 package roots for the amd64 and arm64 desktop builds at upstream Vinix revision `7f173671b6d1f1a8ceda2c693eadbb0eb58c4aa4`. Each profile is additive. Resolve the rows marked `both` together with the rows for the target architecture. The runtime dependencies selected by APK are a separate calculation. [Upstream source comparison](https://github.com/vlang/vinix/compare/a58255423edea821aef9b2a0d10cb4091d59355a...7f173671b6d1f1a8ceda2c693eadbb0eb58c4aa4)

| Profile | How the release consumes it |
| --- | --- |
| `minirootfs` | Both Alpine 3.21.7 minirootfs archives have the same six names in `etc/apk/world`. The v3.21 indexes provide the virtual name `libc-utils` through `musl-utils`. |
| `userland` | Both builders stage Zsh, Vim and btop. The amd64 builder also explicitly stages libuuid. The compact desktop builders remove Vim before distribution. |
| `desktop-toolchain` | Both release builds consume the Alpine `build-base` toolchain. The standalone amd64 userland defaults to development tools off, and the amd64 desktop explicitly enables them. The arm64 compact desktop takes btop from the development archive, BusyBox from the base initramfs, and Zsh, libcap and ldd from its sysroot. The images retain GCC and prune C++ compiler and LTO components. |
| `network` | The shared network builder resolves these roots on each architecture, records them in `/etc/vinix-pkg/base-world`, and stages the Vinix `pkg` frontend. |
| `x11-sidecar` | The release job requires the X11 staging trees and emits separate X11 archives. The rows reproduce the requested Alpine main and community inputs to those trees, including development headers and the three appended libraries. The X11 builder tolerates individual unsuccessful APK fetches and selects files from its sysroot when assembling the bundle. Root membership therefore describes a build input, without asserting that every file is shipped. |

The launchers and policy files for optional desktop apps come from Vinix sources. Application packages fetched after installation fall outside the default-image roots. The native desktop, account and software services, installer and kernel also use Vinix sources. The arm64 release emits an iOS runner sidecar compiled against the guest sysroot or supplied as an explicitly verified static release input. [Release assembly](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/deploy-iso.sh) · [amd64 desktop](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-desktop-amd64.sh) · [arm64 desktop](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-desktop-aarch64.sh)

The upstream profile adds one input row per architecture. Alpine v3.21 selects btop 1.4.0-r0, whose musl, libgcc and libstdc++ requirements already have Vinix providers. The worker's source input checksums and 240-row closures are in `release-inputs/upstream-7f173671`, receipt SHA-256 `f26c013d651aec9ee957e7b6139ff75e96014a2fd0b58f2eb04d573eec7fd758`. The AArch64 desktop now uses a single compositor executable and starts a first-frame watchdog from init. Asahi Mesa remains an opt-in image layer. [AArch64 desktop builder](https://github.com/vlang/vinix/blob/7f173671b6d1f1a8ceda2c693eadbb0eb58c4aa4/scripts/build-desktop-aarch64.sh) · [AArch64 init](https://github.com/vlang/vinix/blob/7f173671b6d1f1a8ceda2c693eadbb0eb58c4aa4/build-support/init-aarch64/initcore/core.v)

The upstream source plan orders 158 packages in 14 stages on each architecture. The desktop metapackage requires btop, the vpac-backed `vinix-pkg` command and the new AArch64 init with its watchdog. The amd64 init script has the same bytes as in the published release, which lets the new profile use its existing archive. The plan retains the tested x86_64 ncurses release 2 and uses release 3 on AArch64, where install selects the cross-strip tool. The recipe checksum in the x86_64 archive matches the recipe at `d56dd35`. The plans are in `release-inputs/upstream-7f173671/order-05`, receipt SHA-256 `a5d77681575cb5d9615ac48e6763ec0f0e99798379d577c6abdf155c9945a539`.

The next source plan selects GCC 14.2.0-2 and Make 4.4.1-4 for both targets. Its dependency edges and the other package versions match the previous plan, with 158 packages in 14 stages. See `release-inputs/upstream-7f173671/order-06`, receipt SHA-256 `b0f43015d853c7f569892b8a45af3c70cdf2fe11e85183ca943b4b856bae98fa`.

The archive scan of `order-05` verified 138 of the 158 planned x86_64 versions and 122 of the 158 AArch64 versions against the build-worker receipts. Its tables record each planned recipe, archive checksum and outstanding prerequisite in dependency order. See `release-inputs/upstream-7f173671/archive-availability-02`, receipt SHA-256 `2a28bea92b9b979a3f022dd20d9bbea71f90f9684c391bc2c8f4e639cb460f58`. Clean installs and guest acceptance for the complete release roots remain pending.

For `order-06`, `tools/release-archives.py` checks each receipt, the archive's package metadata and the SHA-256 of the planned `PKGBUILD.vile`. It matched 118 x86_64 and 124 AArch64 archives to the exact planned recipes. It flagged 21 x86_64 and three AArch64 packages whose archives named a different recipe hash, 19 and 30 packages with missing receipts, and two AArch64 libxml2 archives with different digests for the same version and recipe. The worker matched 23 of the 24 recipe differences to retained source and recorded the exact paths so the existing builds can be reviewed for reuse. See `release-inputs/upstream-7f173671/archive-provenance-01` and `recipe-reuse-candidates-01`, receipt SHA-256 `82a810cc9f33b2ae2454cb25ddaadd4344e7369bd84fafb188e06cfbc62d0664` and `a870d24b2b331d274366280e794dcbdabdabed33e4a51511b023644c1968ea6f`.

The reuse trial selected historical recipe bytes for 17 x86_64 and two AArch64 builds. Both regenerated dependency orders and their edges matched `order-06` byte for byte. A new archive scan matched 135 x86_64 and 127 AArch64 archives against the trial; the latter includes the newly built libxaw. The AArch64 libxml2 manifests record different library payloads. See `release-inputs/upstream-7f173671/reuse-plan-01`, receipt SHA-256 `b406f696aec1c7926f28a84d3ed9592fcf3444aef623356a38bb3c1e206ae65e`.

`release-recipes/reuse.tsv` records the tested recipe variants in Git. Run this loop from the repository root with `$recipes` set to a copy of the recipe directory for one target. The x86_64 musl patch reconstructs the archived recipe bytes for that target. The AArch64 profile keeps its 16 KiB compiler-spec fix. Restore the package directory at each specified revision so local inputs such as Git's `config.mak` match the recipe.

```sh
while IFS="$(printf '\t')" read -r target package revision checksum adjustment; do
    test "$target" = "$arch" || continue
    source_dir="$package"
    strip=0
    if git cat-file -e "$revision:ports/$package/PKGBUILD.vile" 2>/dev/null; then
        source_dir="ports/$package"
        strip=1
    fi
    git archive "$revision" "$source_dir" | tar -xf - -C "$recipes" --strip-components="$strip" || exit 1
    recipe="$recipes/$package/PKGBUILD.vile"
    if test "$adjustment" != -; then
        patch --batch --fuzz=0 "$recipe" "$adjustment" || exit 1
    fi
    printf '%s  %s\n' "$checksum" "$recipe" | sha256sum -c - || exit 1
done < release-recipes/reuse.tsv
```

The two AArch64 libxml2 archives have 1,749 matching exported symbols, including symbol versions and the sizes of exported data. Their SONAME and dependency entries match. Each installed into an independently signed client and its `xmllint` accepted the valid XML fixture and rejected the malformed one in QEMU user mode. The X11 queue already selects the archive with SHA-256 `b5cda4ef51da15ed533f54354aa54bdadf0b604fa3db5cfa1b903ed914206a5e`. Use that same archive for the X11 release feed. See `xorg/arm/libxml2-same-version-01`, receipt SHA-256 `64d1132b297a8a99275126ac6f5538974cc55bf5f570561a330eb5df3ed30663`.

The second reuse trial adds the tested x86_64 Git and AArch64 OpenSSH recipes. It uses the selected AArch64 libxml2 archive and the shared `vinix-release` archive. All 21 source pins reconstructed with matching recipe hashes. Both dependency orders and their edges still match `order-06`. The archive check matched 137 of 158 x86_64 packages and 132 of 158 AArch64 packages. See `release-inputs/upstream-7f173671/reuse-plan-02`, receipt SHA-256 `86006adf587e68849f38aaf48ab820ae4d569dcd1093e3995a8df7d616750ccb`.

The third scan reconstructed all 24 source pins, including the x86_64 GCC runtime, MPFR and desktop init, and again matched both dependency orders and edges. The signed x86_64 MPFR archive round-tripped decimal64 and decimal128 with `ports/mpfr/decimal.c`. See `gnu/numeric-abi-x86-mpfr-reuse-01`, receipt SHA-256 `cf19247bed558445cc059050810e183f17a3c565324dbfae067eb14551037723`. The new scan verified 140 x86_64 and 134 AArch64 archives of 158 per target. See `release-inputs/upstream-7f173671/reuse-plan-03`, receipt SHA-256 `c99b43ac6b8fadb7ba6cc9366c36f51f99e4c529c01da1c2914532f633b8cae9`.

The x86_64 LLVM 17 runtime and development archives bring x86_64 to 148 of 158 verified source outputs. The remaining ten rows list Mesa and the X11 stack in dependency order. AArch64 remains at 147 of 158 while the worker builds LLVM 19. See `release-inputs/upstream-7f173671/llvm17-x86-release-coverage-01`, receipt SHA-256 `617d62bc726335d2a28a421239b375b930b71072763c89e252f862e5a352c0f4`.

After Mesa, the x86_64 build finished Xorg and GLX-enabled Xvfb, the fbdev driver, xinit, the Mesa demos, and `vinix-release-x11`. Xorg reported its version through the SDK's musl loader and all 11 ELFs in its archive passed the page audit. The x86_64 archive scan verified all 158 planned outputs against the exact recipe snapshot. See `release-inputs/upstream-7f173671/x11-x86-release-coverage-01`, receipt SHA-256 `88b649a55a70fb923dd9f1bafa3ad2f6cc2dc266be11168a6f6dfe5140785e8c`.

The AArch64 LLVM 19 runtime and development archives passed their 16 KiB ELF checks. The development archive reused the runtime build directory, and a clean signed installation audited 10 package records, 3,422 paths and 23 target ELFs. The source archive scan verified 149 of 158 planned AArch64 outputs. The remaining outputs are Mesa and the X11 packages that depend on it. See `release-inputs/upstream-7f173671/llvm19-arm-release-coverage-01`, receipt SHA-256 `91d7e32b2139e7970873b23c5953bd4c9ca12087611675764079580eedbf4a51`.

The AArch64 LLVM 19 guest linked to `libLLVM.so.19.1` and generated and ran a native addition function for both test inputs. See `xorg/llvm/aarch64-guest19-01`, receipt SHA-256 `67221db3c31f02ddec4c61ee664a47b7b740e2664a3acb9ffc1446a65a3af6ed`. Restore the build tree and test roots from `foundation/archived-llvm-arm-19-source-01` and `foundation/archived-llvm-arm19-test-roots-01` after checking their archive digests. The respective receipt SHA-256 values are `99b38d5222d95438d5fecb01da9bcaa4f3e3a88bb048c6e88b6e61a6c0b4b47e` and `2a4017e53e9e94fcb682690cae3474cd526711f04b955f957ba316e3d065c7c3`.

AArch64 Mesa 24.2.8 produced the runtime and SDK from a single build. All eight ELFs across the two archives passed the 16 KiB check. The runtime archive SHA-256 is `69ce235007c866045e28e94593811458c0d7706674f204d283ee2d6e04d9b903` and the SDK archive SHA-256 is `60316f3994d169a513d8f32dd23b549bc02bdead3d7877370bd7daa815a87cfd`. The exact recipe scan verified 151 of 158 outputs with both archives. See `release-inputs/upstream-7f173671/mesa-arm-release-coverage-01`, receipt SHA-256 `5ac17c407a11c6fde57d2296d013ec687386e311d7b45667ab195cc740159678`.

AArch64 GLU, Xorg with GLX-enabled Xvfb, the framebuffer driver and xinit passed the ELF page audit, bringing coverage to 155 of 158. FreeGLUT then built with C17, which preserves the callback declarations used by release 3.4.0, followed by the Mesa demos and X11 metapackage. The final archive scan verified all 158 planned outputs on each architecture. It uses the original x86_64 FreeGLUT recipe snapshot and the C17 recipe for AArch64. See `release-inputs/upstream-7f173671/x11-dependencies-arm-release-coverage-01` and `release-inputs/upstream-7f173671/complete-release-archive-coverage-01`, receipt SHA-256 `10e62dcbaa7ec1356342fc165358da83474389f80af49d27bc751fabea359662` and `5075341075a60d9fdd8631f74b7ee236b546aceae8dbd53d543043271f594673`.

Run the audit on the worker with the exact source snapshot and the saved receipt pools. The output includes each rejected candidate and the packages waiting on it. The worker tested the successful Make archive, changed recipe bytes and a wrong archive checksum. See `archive-provenance-controls-02`, receipt SHA-256 `ab654bd7de369594a78f6e5cae0ac49dea1a9c248ec92824f4a7699a5015ccad`.

```sh
python3 tools/release-archives.py "$arch" "$state/order-06/$arch/order.tsv" \
    "$state/source-06" "$report" "$archive_receipts" "$signed_repo/packages.tsv" \
    --extra-recipe "$trusted_keyring_recipe"
```

Both btop 1.4.0-1 archives were built against the signed Vinix musl and GNU C++ runtime and checked for their target ELF layout. Each published Vinix kernel booted an eight-package signed root, ran btop's version and help commands, and found the installed theme and manual. See `release-inputs/upstream-7f173671/btop-build-01` and `btop-guests-05`, receipt SHA-256 `888b9bec6a542a464a7f22c5689e894188b1fb1bd22ef8704b91b4bf00aa77a9` and `7c67d8d52bd24eee7c800076b3f3a4407e6c4dc7215fdaa91583873ba906cdcc`. The upstream AArch64 init and watchdog were also built from source and passed static linkage and 16 KiB load-segment checks. See `init-arm16-01`, receipt SHA-256 `20ae3a3806e753b35483f30cb9444f2b9c5aaf11d1e0f00f01b9a0660b4a784d`.

The earlier btop fixture disks were compressed and checked against their original hashes. Restore them from `foundation/archived-btop-regression-disks-01` using `archives.sha256` and the original paths, modes and timestamps in `restore.tsv`. The receipt SHA-256 is `0d17f27381705632e8a2c3ceeb113ee36f871ee023efc00e7549870580c8f640`.

The new AArch64 init also booted a 15-package signed root on the November 28 kernel. The guest verified the watchdog's checksum and observed its process alongside the native graphical session and first-boot registration screen. The fixture used the five native desktop and service binaries from the checksum-pinned published image. See `release-inputs/upstream-7f173671/desktop-arm16-guest-03`, receipt SHA-256 `ae707d9f87deaa8f6d9492c0039d2c94b9867de821b50b5cc7b709b14d310cdf`.

The X11 development sysroot feeds source builds of Xorg/Xvfb 21.1.16 and xf86-video-fbdev 0.5.1. The server's legacy GLX stack additionally consumes four pinned Alpine v3.20 packages on each architecture. These inputs need their exact versions even when the v3.21 scope graph already contains a newer package of the same name. [X11 builder and version pins](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-x11-aarch64.sh)

| v3.20 legacy package | Version |
| --- | --- |
| `mesa-dri-gallium` | `24.0.9-r1` |
| `mesa-gl` | `24.0.9-r1` |
| `mesa-glapi` | `24.0.9-r1` |
| `llvm17-libs` | `17.0.6-r2` |

For an inventory of the actual base archive and the index-resolved candidates, pass the archive's `lib/apk/db/installed` as the fifth argument to `release-closure`. Keep rows for different versions of the same name. The base archive supplies `busybox-binsh` and `ssl_client`, and the later network layer can refresh libraries already present. Both 3.21.7 archives contain 15 installed package records.

```sh
tar -xOf "$minirootfs" ./lib/apk/db/installed > "$state/installed"
"$state/release-closure" "$arch" profiles.tsv "$main_index" "$community_index" \
    "$state/installed" > "$state/release-inputs.tsv"
```

In this mode, `x11-sidecar` means that the release script requests the package by name. `x11-index-dependency` means the APK metadata pulls it into the dependency calculation. Verify those candidates against the source build or a file used by the image. The final staging commands remove the current Gallium and LLVM 19 libraries and copy the legacy DRI directory, `libGL.so*`, `libglapi.so*` and `libLLVM-17*.so` from the older stack. A packaged sidecar must give each installed path a single owner. [X11 file selection](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-x11-aarch64.sh#L475-L515)

Both desktop builders then remove `libOSMesa.so*`, `libGLU.so*` and `libxatracker.so*` from the sidecar and omit files already present in the finished image. The arm64 software configuration also installs regular copies of the legacy GL and glapi libraries under `/usr/lib/vinix-x11-software`, with the current EGL and GBM libraries under its `egl/` subdirectory. It places the software DRI drivers under `/usr/lib/dri` and converts their symlinks to hard links. Check the sidecar against its corresponding image when verifying ownership and graphics loading. [amd64 bundle](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-desktop-amd64.sh#L416-L435) · [arm64 bundle](https://github.com/vlang/vinix/blob/a58255423edea821aef9b2a0d10cb4091d59355a/scripts/build-desktop-aarch64.sh#L183-L250)

## Replacing the 15 minirootfs packages

| Alpine input | Vinix owner or work needed |
| --- | --- |
| `musl`, `zlib` | The `musl` and `zlib` ports own the target loader, C library and compression library. |
| `libcrypto3`, `libssl3` | The `openssl` port builds both shared libraries from one source. |
| `ca-certificates-bundle` | The native bundle provides `/etc/ssl/cert.pem`, the concatenated CA store, the individual Mozilla authorities and the published `/etc/ssl1.1` aliases. The separate maintenance port supplies `update-ca-certificates`, `c_rehash` and the default trust selections. |
| `busybox`, `busybox-binsh` | The BusyBox port owns `/bin/sh`. Both release kernels booted the signed BusyBox 1.38.0-5 port and exercised its applet symlinks and run-parts hook. The combined release roots check those paths against the rest of the installed packages. |
| `ssl_client` | The `ssl-client` port builds `/usr/bin/ssl_client` against OpenSSL. Both architectures ran BusyBox wget with the packaged helper, fetched the expected bytes with the installed test CA, and rejected an unrelated CA and a wrong hostname. |
| `musl-utils`, `scanelf` | The source-built `musl-utils` supplies `getconf`, `getent`, `iconv`, `ldconfig` and a target-specific musl `ldd` wrapper. Its `ldconfig` script uses the packaged `scanelf` from pax-utils. Both ports passed x86_64 recipe checks and installed together in the signed userland root. Verify the arm64 toolchain against its own loader. |
| `alpine-release` | `vinix-release` supplies the OS identity and banners. The image builder supplies the image-specific `/etc/vinix-release` tag. |
| `alpine-baselayout`, `alpine-baselayout-data` | `vinix-accounts` supplies the initial account databases, `vinix-filesystem` supplies directories, runtime links and host/login policy, and `netbase` supplies service and protocol names. A signed upgrade preserved edited passwd, group and shadow and wrote the changed default group to `group.pacnew`. Check service-account consumers and the release-specific init configuration during image assembly. |
| `apk-tools`, `alpine-keys` | `vpac` handles package transactions, `vinix-pkg` supplies the user-facing `pkg` command, and `vinix-keyring` packages the independently pinned certificate. Both architectures passed signed upgrades through `pkg` and rejected a modified index through the signature verifier. Publication needs the release signer's certificate. |

The inventory for `iso-2026-11-28` used the pre-btop profile. It yielded 239 input rows per architecture, including 229 distinct binary names and 135 source origins. Of the 229 names, 50 occur only through X11 index dependencies. To reproduce the tables for those published assets, use `git show 9f35e73:profiles.tsv` to recover the pinned profile. Keep the per-architecture inventory outside Git beside its input hashes.

`tests/index-dependencies.py INVENTORY IMAGE_NEEDED X11_NEEDED REPORT` joins the selected APK records to their requesting packages and to the `DT_NEEDED` tables from the published image and sidecar. On both architectures, one of the 50 index-only names provides a SONAME with a direct released ELF consumer. The current Mesa EGL and GBM libraries use `libwayland-server.so.0`, supplied by the Vinix `wayland` port. This scan covers ELF linkage. The Mesa build and runtime checks also track host generators, headers and libraries loaded through `dlopen`. The reports are in `foundation/release-index-dependencies-01`, receipt SHA-256 `48f72aa002190a0ee74be60c5ae5e7d334fa4b9a939b7aa62236b65a10d7c719`.

## Files in the published release

The worker compared the default ISOs and X11 archives for release `iso-2026-11-28` at Vinix revision `c34a6707e1d8d3a23d0b1bfe6e6dbb16290e4f75`. All four asset SHA-256 values match the release metadata. The six network, userland and X11 input scripts match the original inventory revision `a5825542` byte for byte. The two desktop script differences select a V compiler flag. The deploy script differences change the release text. Both published initramfs archives contain an empty `/lib/apk/db/installed` and the same nine names in `/etc/vinix-pkg/base-world`. [Published assets](https://github.com/vlang/vinix/releases/tag/iso-2026-11-28)

The worker verified that the two extracted initramfs files match their original ISO members byte for byte, and reclaimed the space used by the extracted copies. Verify `iso-archives.sha256` and extract the original member with `bsdtar -xOf` when replaying the historical inventory. Restore each extracted file's checksum, mode and modification time from `restore.tsv`. See `foundation/recover-initramfs-from-original-iso-01`, receipt SHA-256 `7f5c78391a13e722c8e05a245cea9ef59143456e51f5a073f6e79153c148fc1c`.

| Result for an Alpine package-version row | amd64 | arm64 |
| --- | ---: | ---: |
| At least one matching published file or symlink | 165 | 161 |
| A path exists but every compared value differs | 11 | 12 |
| No matching path or relocated library found | 63 | 66 |
| Input unavailable | 0 | 0 |
| Total rows checked | 239 | 239 |

Matching rows span 99 amd64 and 98 arm64 source origins. The comparison includes exact bytes at the same path, matching symlink targets, symlinks materialized as matching regular files, and shared libraries copied under the same basename in another directory. For minirootfs records it compares paths and the SHA-1 values from the original installed database. A match establishes shared content. Identical files can occur in multiple input versions. A different value can result from stripping, local edits, an overlay or a different release version.

The worker joined those inputs to its source plan, package receipts and installed databases. Snapshot 08 orders 156 recipes in 15 dependency stages on each architecture. All 165 matching amd64 rows and all 161 matching arm64 rows have a named Vinix source provider. The other 74 amd64 and 78 arm64 rows remain candidates from the build inputs. Nineteen candidate origins have no target recipe in that snapshot. Some supply build-host tools, including Clang, libclc and the SPIR-V translator used to generate Iris shaders. The disposition tables give separate columns for planned, built and installed providers, plus the outstanding check for each input. See `foundation/release-input-disposition-01/{x86_64,aarch64}/inputs.tsv`, receipt SHA-256 `f896b9758b57eea178a067da3d80e29aace2f729acf87882774df290e622c35a`.

All four pinned legacy Mesa/LLVM packages have exact matches on both architectures. None of the 50 rows reached solely through the X11 APK index has a matching published file on either architecture. Source builds can still need those packages' headers or tools. For example, the `build-base` metapackage contributes dependency metadata and has no payload files.

To reproduce, first build the release-closure inventory above for each architecture. Verify the published assets against their recorded digests and extract each initramfs from its ISO. Run with Python 3.11 or later and curl on the build machine. The comparison reads archive members and writes reference APKs to a separate cache.

```sh
bsdtar -xOf "$release/vinix-amd64.iso" boot/initramfs.tar.gz > "$state/initramfs.tar.gz"
python3 tools/release-files.py "$state/all.tsv" "$state/installed" \
    "$state/initramfs.tar.gz" "$release/vinix-x11-amd64.tar.gz" \
    "$state/reference-apks" "$state/comparison"
```

`$state/installed` is from the Alpine minirootfs. Use the corresponding arm64 assets and a fresh output directory for the other target. The worker keeps the four published assets, input hashes and detailed manifests in `musl-busybox-CqkBEA/release-inputs/iso-2026-11-28`. Under each architecture, `comparison/packages.tsv` gives the input hash and counts per candidate, and `comparison/package-files.tsv` lists the evidence per path. The package summaries have SHA-256 `09ad06488a1f35e7bc6e5410e743a09f478cc5773e3227c7745c237255133017` (amd64) and `810b8612a6e786f412f1882022542978c7f43a4d2a5b328e3286fa63c021d2d4` (arm64).

## Tracking replacement owners

The refreshed candidate `vinix-ports-candidate-20261201` has 158 verified source outputs in 14 stages per architecture. The worker's `foundation/release-mode-migration-coverage-01` directory contains `order/order.tsv`, `order/edges.tsv` and `scan/coverage.tsv` under each target. Start with `receipts.sha256`, whose SHA-256 is `2d407931a4f769589cfe4ffb77d2e414524c2505278882345d51acec11acb2ea`. The two signed offline feeds contain 152 archives each. The corresponding closure tables under `foundation/release-mode-migration-cold-roots-01` record which versions are in the desktop, desktop-plus-X11 and offline seed profiles. [Feed and closure checks](tests/FEED.md#assemble-release-inputs)

The refreshed candidate's cold clients also passed the required owner checks. The worker verified that `vinix-pkg` owns the installed permission migration, `vinix-accounts` owns `/etc/passwd`, and the Mesa and Xorg packages own the expected EGL, GLX and software DRI paths. It streamed both exact candidate initramfs files to confirm that the vpac database and permission migration are present and that the Alpine package manager, database and trust paths are absent. See `foundation/release-mode-migration-required-owners-01`, receipt SHA-256 `6cad45c35c5408d94f8f5dec22a2924a01b07e5f4079e10d9419ed5b16d3a494`.

The refreshed comparison traces 696 published GCC paths on x86_64 and 588 on AArch64 to package-owned paths under the Vinix compiler triplet. It checks the driver links, headers and compiler internals against the signed installed database. All 165 amd64 and 161 arm64 reference input rows with matching published files have an installed provider backed by a verified source archive. See `foundation/release-mode-migration-gcc-owners-01`, receipt SHA-256 `6b8bd8c685f5386f1b33adedd89758d378281c5239e127e926325cc2ca310bb9`.

Run the owner comparison against an installed vpac root on the build worker. It reruns the installed-root auditor, then joins each published path to its actual vpac owner. It retains the original Alpine binary, version, repository and image or sidecar layer. The summary gives the expected Vinix packages, their presence in the signed root and an outstanding check for each input. To inventory an architecture awaiting its first root, omit both client options.

```sh
python3 tools/release-owners.py x86_64 "$release/amd64/comparison" "$work/owners" \
    --client "$work/client" --auditor "$work/installed-root"
python3 tools/release-owners.py aarch64 "$release/arm64/comparison" "$work/arm-pending"
```

Pass `--require-owner PATH=PACKAGE` for each replacement that must exist in the signed root. The worker checked the shell, desktop init, OS identity, vpac, the `pkg` frontend, the keyring, GCC and `ssl_client` in fresh 70-package x86_64 and 69-package AArch64 clients. Both reported `ID=vinix` and had no `/sbin/apk`, Alpine release file or Alpine key directory. A control naming vpac as the owner of `/usr/bin/pkg` failed before writing a report. See `foundation/release-desktop-required-owners-02`, receipt SHA-256 `13bfc67c7890b24c8150574202c0f0f818de8f7c2aa07d1743fc9179007704dd`.

Recover those cold clients from `foundation/archived-desktop-owner-clients-01/desktop-owner-clients.tar.zst`. The archive record has receipt SHA-256 `a6b7879e41b6df2dc3730da886acd90f3949f0647071f881ac1081bc5bc8967d`. The worker moved the archive to disk-backed storage as recorded in `foundation/offloaded-audit-bundles-05`, receipt SHA-256 `ceed7f50ec9bee061fe2ef8be4aa10ab3bc189a15abbdd117a00e79ea9ddb8b4`. Verify the archive with `archives.sha256` after copying it back, then extract from the project directory to restore `restore-paths`.

The 62-package x86_64 root for the November 28 image had 3,899 matching input/layer/path observations. It had 928 with an expected owner, 117 with another owner and 2,854 without an owner in this snapshot. The same path can appear in more than one Alpine package version or release layer. Rebuilt bytes normally differ, and matching an owned path still leaves ABI and runtime behavior to verify. The arm64 baseline had 4,019 observations awaiting an installed root. The worker retains the per-row results and hashes in `amd64/owners-62` and `arm64/owners-pending` beside the release comparisons.

The first arm64 SDK provided 231 of those 4,019 matching paths under their expected owner. The comparison in `arm64/owners-runtime-01` records the other 3,788. Both architectures' owner tables now assign the versioned GCC runtime libraries to `gcc-libs`.

The 106-package x86_64 root passed the installed-root audit for 17,128 paths and 273 target ELFs. The 27-package arm64 root passed for 1,967 paths and 31 target ELFs. Vinix packages the individual Mozilla authorities in `ca-certificates-bundle`, the update tools and configuration in `ca-certificates`, and the login banner in `vinix-release`. Applying those ownership rules to the published paths gives 1,250 expected owners and 2,649 missing original paths on x86_64, and 556 expected owners and 3,463 missing original paths on arm64. The worker records the per-file results in `foundation/split-owners-01`, receipt SHA-256 `e1404e666c4035989856488ab77253cfb48bfec023cc44d43ef30ddab42ac9c1`.

The same checker writes `relocations.tsv` for original paths whose expected owner installed the file under a new path. The 106-package x86_64 root has 850 such versioned Zsh paths, 335 X11 bitmap font paths, 135 binutils target paths and 40 terminal descriptions. They account for 1,360 of the 2,649 missing original paths. A relocation records a path and its installed owner. The files, their consumers and their behavior can then be checked in the guest. The worker retains both architectures' tables in `foundation/relocations-01`, receipt SHA-256 `244339f89da83ab65177fa2fd34f75d5fa402a0cd13607e522fa881097911a62`.

On both architectures the published X11 sidecar retains one matching GLU development file, `usr/include/GL/glu.h`, assigned to `glu-headers`, and two libelf paths assigned to `libelf`. The current Mesa DRI modules belong to `mesa`. The v3.20 modules belong to `mesa-glx-legacy`. The reference comparison distinguishes the two branches even when the Alpine binary names match. See `foundation/graphics-owners-02`, receipt SHA-256 `1fab0e9d2ab6b298471b10326d2e51b26de2b8efc1dc2fdca81fb344e84f17c9`.

`replacements.tsv` records the native owner for repository keys, OS identification and package management. The audited 106-package x86_64 root supplies `vinix-keyring` for all 43 distinct Alpine public-key paths and `vinix-release` for operating system identification. Seeding the installed certificate with the independently supplied test fingerprint verified the signed repository index. The root's `etc/os-release` contains `ID=vinix`. Its package-manager row still requires an installed `usr/bin/vpac`. The reference table preserves the original missing paths and the expected and installed owner separately. See `foundation/native-substitutions-02`, receipt SHA-256 `928b4bb088a1305fc66871b9a6c5d3c3d4b7c34a70daef6c6fddd35a2fb46c96`.

Both targets also passed a fresh signed install of musl, `vinix-accounts`, `vinix-filesystem` and `netbase`. Each root had 252 owned files and links and six target ELFs. Run `python3 tests/layout.py "$client/root"` after the installed-root audit to check the modes on shadow, root and the temporary directories, the runtime symlinks and the account and network defaults. The worker retains both runs in `foundation/layout-03` with receipt manifest SHA-256 `d5c1cba079ab9cb1f04f2de7f17ab9d270e9066fc2472ac486fd079fa1139a1e`.

The next clean x86_64 install resolved 129 signed packages in ten dependency stages. The auditor counted 18,170 owned files and links and 334 target ELFs. BusyBox 1.38.0-5 owned the shell, and `vinix-desktop-init` owned a byte-identical copy of the published x86_64 PID 1. The X11 bitmap font hook populated the index during installation. Of 3,899 matching release observations, 1,608 had their expected owner at the published path, and 1,360 more had documented relocations. The remaining work includes the native GCC and Mesa stacks, vpac and guest checks. See `foundation/desktop-owners-04`, receipt SHA-256 `819fd43ec280e519dbfa41e1628a5822faedf7f5059c03fd4bdf3e8d6bc24e9b`.

The x86_64 path fixture booted the published kernel with a 19-package signed root. It loaded Zsh's attribute, line-editor and completion modules, initialized completion, read the linux, alacritty and xterm-256color terminfo entries, found the indexed Misc Fixed bitmap font, and executed the target-prefixed GNU assembler and linker. The serial transcript is in `foundation/relocated-guest-x86-01`, receipt SHA-256 `c6b8615194003d7ee9490682127a0b2d477b35bac8d37282f97ac94e8bb4eeab`. A separate audit of the 129-package root ran the installed musl loader over all 158 dynamic executable paths on the x86_64 build worker. See `foundation/abi-desktop-129-01`, receipt SHA-256 `9b07bc02aa03c6c5a30411ec760865648f39297d6c270cd8f0e973165a37337b`.

Two more Zsh 5.9 completions have verified replacements in 5.9.2. The release kernel ran `compinit` and checked that `pmap` selected `_pmap` from the Unix directory and `chcon` selected `_selinux`, bringing the x86_64 relocation count to 1,362. Both signed SDKs' public `unistd.h` produced the original LP64/OFF64 feature macros. The x86_64 owner table records the CA updater for the generated certificate bundle and hash links and the desktop PID 1 for default startup. See `foundation/relocated-guest-x86-02` and `foundation/release-native-owners-03`, receipt manifests `f6df0b88ba418f246874810377330ee7f1c72878b213b053f5c1c0f21bcbfee5` and `15ad4349545783af2425379d57b4ade68fdc4cbdcd268455d8e7613dff3773d8`.

The x86_64 first-boot registration screen ran with a clean, 15-package vpac root and its packaged release PID 1. The test added the five native Vinix programs from the checksum-pinned release initramfs and checked their hashes inside the guest. The guest observed both the graphical session and the registration process, then sampled at least 24 colors from the 1024×768 framebuffer. Reproduce this with `tests/desktop-guest.py`. The worker retains the manifest and serial transcript in `foundation/desktop-registration-x86-01`, receipt SHA-256 `0f0a3bc88bbb2b4921df92510163a43afbaaf8f683b05fe8bf180a62f9888129`.

The arm64 desktop init uses the Vinix V generator and freestanding syscall implementation at revision `c34a6707e1d8d3a23d0b1bfe6e6dbb16290e4f75`. Clang's builtin headers supply the integer types. The worker checked the generated executable's entry point, syscall symbol, static linkage and four 16 KiB load segments. See `foundation/desktop-init-arm-probe-06/receipts.sha256`, SHA-256 `42ef835ad6544be6fbe87f6ee8bc7f068ba6b4ac99a10449ec6a674b69807907`. The signed arm64 desktop installation and its first-boot test are subsequent checks.

`tests/library-upgrades.py` reads the actual shared libraries in the checksum-pinned release initramfs and the replacement files in an audited root. It checks the ELF target, SONAME, provider ownership and dynamic exports, including symbol versions and exported data sizes. PCRE2's two x86_64 libraries retained all 77 and 6 compared exports, and zlib retained all 95. Their new implementation filenames are in `foundation/release-library-interfaces-01/interfaces.tsv`, receipt SHA-256 `11ddb4daf9f4b2d231c512b3b9e16f92dd2ccdb1192fff0130a6be5037fa971b`. OpenSSL 3.5.9-3 retained all 580 libssl exports. Its libcrypto lacked the three published NIST prime-field method symbols for 224, 256 and 521 bits. See `foundation/release-ssl-interfaces-01/known-differences.sha256`, SHA-256 `679aab5f1a2d7d4beb4853872ba45b30a4b875c27fb70b5ca6ffa708340105ce`.

OpenSSL 3.5.9-4 on x86_64 enables those three methods. Its recipe creates and frees an EC group with each method. The fresh signed installation supplies all 5,426 published libcrypto exports and all 580 libssl exports. See `foundation/openssl-ec-04/interfaces.tsv` and its receipt manifest, SHA-256 `269a3326b99eacb2691fd370bf17f828750b28d5feaff4be6c48217c4a7134b3`.

On aarch64, the signed BusyBox build SDK contains 12 packages, 1,497 owned files and links and 15 target ELFs. OpenSSL 3.5.9-5 supplies all 5,423 libcrypto exports and all 580 libssl exports from the published aarch64 image. Zlib 1.4-3 supplies all 95 compared exports. The three interface comparisons and the SDK receipt are recorded in `arm/abi16/release-ssl-01/receipts.sha256`, SHA-256 `fa5eef5427d1d9edc8d4a08a198f55b7715516ceff7494ae82831a117154ceb8`.

The signed aarch64 PCRE2 installation supplies all 77 published exports from `libpcre2-8` and all six from `libpcre2-posix`. The worker recorded both comparisons alongside the OpenSSL and zlib results in `arm/abi16/release-library-interfaces-01`, receipt SHA-256 `52f4a3b602d2350c6d6b0d6a00338b387d4827f84d6f2357fa69f3cff82435af`.

To survey the whole release initramfs, pass `--system-providers providers.tsv` to `tests/library-upgrades.py` in place of individual library arguments. It examines every regular shared-library ELF in `/lib` and `/usr/lib`, resolves its SONAME to an installed owner, and records absent providers and differing exports. The 129-package x86_64 root fully covered the exports for 51 of 69 regular library paths. Twelve had no installed provider and six had export differences, including the earlier OpenSSL build. Multiple paths in the release contain the same library. The nine-package arm64 bootstrap root covered its loader, had 68 missing providers and contained no replacement for the release's native OBS module without a SONAME. See `foundation/system-library-interfaces-01`, receipt SHA-256 `cdf961b747c2abcf7c90f0a5d011c783a16ad97e8aedb091f317c76628870381`.

`tests/release-imports.py ARCHIVE SHA256 REPORT SYMBOL...` searches undefined dynamic symbols in the original binaries. Across 240 amd64 image files, 114 amd64 X11 files, 221 arm64 image files and 120 arm64 X11 files, no binary imported `_dlstart` or Zstd's deprecated experimental `ZSTD_copyCCtx` and `ZSTD_copyDCtx`, removed upstream in 1.6.0. The same scan found no direct imports of the five differing GMP helpers or the nine MPFR cache and default-state symbols. It found `ZSTD_decompress` in all four layers and `mpfr_init2` in both images. The scan measures link-time imports. MPFR's per-thread defaults need a runtime test independently. See `foundation/release-dynamic-imports-01`, receipt SHA-256 `2e5ff31cdbc7c255a15ba8b8da25749c1633e102245f89a95fe8dcdcdd9072a5`.

With `--dependencies needed.tsv` the same command records each ELF's library dependencies. Across both images and their X11 bundles, only `/sbin/apk` links to `libapk.so.2.14.0`. The native desktop still uses apk through two other interfaces. The first-run selector invokes `/sbin/apk search --exact`, and System Information reads `/lib/apk/db/installed`. Both images also ship a 49,083-byte `/usr/bin/pkg` shell frontend that runs apk transactions. The cutover needs a vpac repository query for the selector, vpac records for System Information, and a working native backend for the published `pkg` commands. Test all three interfaces in the guest alongside first-boot registration. See `foundation/release-dependency-edges-01` and `foundation/release-pkg-callers-01`, receipt manifests `b003d96cba8b6d0a6ca4461865241b2815657b309f1fac8844cdd5f0806b67c2` and `6ec3399d9c79ceb33cd4099c9fad7d22d270f04595227fb1ba472bb80cbead49`.

`vinix-pkg` owns `/usr/bin/pkg` in the vpac-installed desktop root. Its `search --exact` command returns the matching package name or empty output when the signed index has no exact match. It translates `x11` into the `vinix-release-x11` metapackage. The candidate desktop's first-run helper uses the `pkg` command, and System Information reads installed vpac records.
