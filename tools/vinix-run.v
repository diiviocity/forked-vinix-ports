// Run a dynamically linked target program against the installed musl libraries.
module main

import os

fn run(args []string) ! {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	host := os.uname().machine
	arch := os.getenv_opt('VPAC_TARGET_ARCH') or { host }
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(root) {
		return error('vinix-run requires a target musl SDK in VPAC_MAKEPKG_ROOT')
	}
	mut libraries := [os.join_path(root, 'usr/lib'), os.join_path(root, 'lib')]
	mut start := 0
	if args.len >= 2 && args[0] == '--library-path' {
		libraries.prepend(args[1].split(':'))
		start = 2
	}
	if args.len <= start {
		return error('usage: vinix-run [--library-path DIRS] PROGRAM [ARG ...]')
	}
	loader := os.join_path(root, 'lib', 'ld-musl-' + arch + '.so.1')
	if !os.is_file(loader) {
		return error('missing installed loader: ${loader}')
	}
	mut cmd := [loader, '--library-path', libraries.join(':')]
	cmd << args[start..]
	if arch != host {
		cmd.prepend('qemu-' + arch)
	}
	os.execvp(cmd[0], cmd[1..])!
}

fn main() {
	run(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
