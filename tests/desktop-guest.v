import os
import portlib

const initramfs = {
	'x86_64':  '8be0f76685936c66d40609f62ad7ad5d2b231e6778678618a445e7fe83ce54da'
	'aarch64': 'a32afaa82a33096256280086bacbc39873e36a2e3ecd81c5504960b9034ec4f9'
}
const programs = ['usr/bin/vinix-desktop', 'usr/sbin/vinix-session', 'usr/sbin/vinix-account',
	'usr/sbin/vinix-authd', 'usr/sbin/vinix-system']

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn overlay(path string, arch string, root string) ! {
	portlib.require(portlib.sha(path)! == initramfs[arch], 'release initramfs checksum mismatch')!
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut found := map[string]bool{}
	for {
		item, available := archive.next()!
		if !available { break }
		name := item.name.trim_string_left('./')
		if name !in programs { continue }
		portlib.require(item.regular() && item.mode & 0o111 != 0 && name !in found, 'expected a native executable at ${name}')!
		target := os.join_path(root, name)
		portlib.reject_symlink(root, name)!
		portlib.require(!portlib.exists(target), 'native overlay would replace /${name}')!
		archive.extract(target, [])!
		os.chmod(target, 0o755)!
		found[name] = true
	}
	portlib.require(found.len == programs.len, 'missing release programs: ${programs.filter(it !in found)}')!
	record_native_programs(root)!
}

fn record_native_programs(root string) ! {
	mut checked := ['sbin/init', ...programs]
	watchdog := 'usr/libexec/vinix-desktop-watchdog'
	if os.is_file(os.join_path(root, watchdog)) { checked << watchdog }
	mut body := ''
	for name in checked {
		path_in_root := os.join_path(root, name)
		portlib.require(!os.is_link(path_in_root) && os.is_file(path_in_root) && os.is_executable(path_in_root), 'expected an installed native executable at /${name}')!
		body += '${portlib.sha(path_in_root)!}  /${name}\n'
	}
	portlib.write_new(os.join_path(root, 'desktop-programs.sha256'), body)!
}

fn run() ! {
	if os.args.len == 3 && os.args[1] == '--record-native-programs' {
		record_native_programs(os.args[2])!
		return
	}
	options := portlib.args(os.args[1..], 'desktop-guest.v ARCH KEYS REPO AUDITOR SDK INITRAMFS BOOT ISO WORK', 9, 9, [], [])!
	arch := portlib.architecture(options.pos[0])!
	path := options.pos[1..].map(os.real_path(it))
	keys, repo, auditor, sdk, input, boot, iso, work := path[0], path[1], path[2], path[3], path[4], path[5], path[6], path[7]
	os.mkdir(work)!
	client := os.join_path(work, 'client')
	root := os.join_path(work, 'root')
	portlib.logged(os.join_path(work, 'install.log'), ['feed', 'install', keys, repo, arch, client,
		'--fakeroot', 'vinix-desktop-init', 'vinix-accounts', 'vinix-release', 'netbase'])!
	portlib.logged(os.join_path(work, 'audit.log'), [auditor, arch, client])!
	portlib.run(['cp', '-a', os.join_path(client, 'root'), root])!
	overlay(input, arch, root)!
	os.cp(os.join_path(root, 'desktop-programs.sha256'), os.join_path(work, 'desktop-programs.sha256'))!
	portlib.logged(os.join_path(work, 'compile.log'), ['env', 'VPAC_MAKEPKG_ROOT=${sdk}', 'vinix-cc',
		'-Wall', '-Wextra', '-Werror', '-O2',
		os.join_path(portlib.root, 'tests/userland/framebuffer.c'), '-o',
		os.join_path(root, 'framebuffer-check')])!
	helper := os.join_path(portlib.guest_dir(root, 'usr/libexec')!, 'vinix-version-check')
	portlib.write_new(helper, '#!/bin/sh\nexec /bin/sh /userland-check.sh\n')!
	os.chmod(helper, 0o755)!
	mode := if arch == 'aarch64' { '--aarch64-fixture' } else { '--fixture' }
	portlib.logged(os.join_path(work, 'boot.log'), [boot, root, iso, os.join_path(work, 'guest'),
		mode, os.join_path(portlib.root, 'tests/userland/desktop.sh')])!
	mut logs := os.ls(work)!.filter(it.ends_with('.log'))
	logs << ['guest/serial.log', 'desktop-programs.sha256']
	logs.sort()
	portlib.write_new(os.join_path(work, 'receipts.sha256'), portlib.receipt(logs, work)!)!
}
