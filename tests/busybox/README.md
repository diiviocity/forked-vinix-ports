# Boot the packaged shell on AArch64 Vinix

Install `musl` and `busybox-bootstrap` by name into a clean test root from a
signed aarch64 feed. The released AArch64 kernel uses 16 KiB pages. Use
`musl>=1.2.6-4` and its packaged GCC specs to build executables and shared
libraries. The sysroot test checks load-segment alignment and file-offset
congruence on the loader, a shared object and a dynamically linked program.

On the x86-64 Linux builder, put an AArch64 musl GCC cross toolchain and
`qemu-system-aarch64` on `PATH`. Set `CROSS_COMPILE` to that compiler's
tool prefix and set `AARCH64_EFI_CODE` and `AARCH64_EFI_VARS` to a matching
non-secure-boot AAVMF firmware pair. The harness copies the variables template
to the new output directory.

```sh
v -o "$work/boot-test" tests/busybox/boot.v
"$work/boot-test" "$installed_root" "$vinix_arm64_iso" "$work/arm-guest" --aarch64-musl
```

The harness rebuilds the ISO with the supplied release's kernel and Limine
bootloader. It uses a diskless QEMU virt machine with GICv3. The probe
checks BusyBox init, shell arithmetic, applet links, `uname -o`, and the
Vinix allocator's `malloc_trim`. It compares the SHA-256 of the executable
and the dynamic loader printed in the guest with their installed files.
For a full desktop transaction, set `VINIX_QEMU_MEMORY_MIB=2048` to use the
same guest memory as the default desktop smoke test. Userland fixtures use
512 MiB by default.

For the full release applet check, install `busybox`, `busybox-init` and their
runtime dependencies into a separate root. The fixture checks the target
of every path in `/etc/busybox-paths.d/busybox` and executes a `run-parts`
hook.

```sh
"$work/boot-test" "$release_root" "$vinix_arm64_iso" "$work/arm-release" \
    --aarch64-fixture tests/busybox/release.sh
```

## Verified worker runs

The 2026-11-30 AArch64 bootstrap used the 2026-11-28 Vinix release ISO,
the harness at `5e65700`, the musl recipe at `784ae32`, and the bootstrap
recipe at `6986ca6`. The serial log ends with `VPAC BUSYBOX GUEST PASS`.
Its SHA-256 is
`ef5efe3ac2c165bf5c7459cab4d57b383221c50029ac8471613cebf02e72d4d7`.
The complete image and digest manifest are in the private worker's
`arm/coverage/musl-r4/aarch64` directory. The operator's copy of the
serial log and manifest is in
`~/.local/state/vinix/ports/arm-bootstrap-wbSzWP/receipts/musl-r4/aarch64`.

The x86-64 release guest from the same day verified 298 installed BusyBox
links and ran the hook. Its serial log SHA-256 is
`2adfdde432ff131e42dea57527fdd99946aa4608156d10887f1e5686d3bbfeb4`.
The corresponding worker directory is `arm/coverage/release-x86_64`.

The AArch64 release guest used BusyBox 1.38.0-5 and the published 16 KiB Vinix kernel.
On the worker, the signed root audit verified six packages, 856 owned files and
links, and 15 target ELFs. The fixture checked the installed applet links and
ran the hook. The serial log SHA-256 is
`8e3e5f4a36d8dbbbda47cec5b3cbbacadcb413d263b79a0c9c86de6fba06cfe0`.
The worker retains the owner report, boot log and image in
`arm/coverage/release-aarch64`, manifest SHA-256
`69ab8c9889a56f8a332d83d8527af3e3126853a812259cd7ad1e32cc1a4ad70e`.
