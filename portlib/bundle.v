module portlib

import os

pub const release_commands = ['usr/bin/Xorg', 'usr/bin/Xvfb', 'usr/bin/Xvfb-glx', 'usr/bin/startx',
	'usr/bin/vinix-wine-host', 'usr/bin/vinix-xinput']

fn tree(dir string, sub string, mut result map[string]u32) ! {
	for name in os.ls(os.join_path(dir, sub))! {
		relative := if sub == '' { name } else { sub + '/' + name }
		info := os.lstat(os.join_path(dir, relative))!
		result[relative] = info.mode
		if info.mode & 0o170000 == 0o040000 {
			tree(dir, relative, mut result)!
		}
	}
}

pub fn overlay_paths(base string, full string) ![]string {
	mut before := map[string]u32{}
	mut after := map[string]u32{}
	tree(base, '', mut before)!
	tree(full, '', mut after)!
	for relative, mode_bits in before {
		require(after[relative] == mode_bits, 'X11 install removed or replaced /${relative}')!
		mode_type := mode_bits & 0o170000
		if mode_type == 0o040000 { continue }
		old := os.join_path(base, relative)
		new := os.join_path(full, relative)
		matches := if mode_type == 0o120000 {
			os.readlink(old)! == os.readlink(new)!
		} else if mode_type == 0o100000 {
			same_bytes(old, new)!
		} else {
			false
		}
		require(matches, 'X11 install changed /${relative} from the desktop root')!
	}
	added := keys(after).filter(it !in before)
	for relative in added {
		require(after[relative] & 0o170000 in [u32(0o040000), 0o100000, 0o120000], 'unexpected sidecar entry type for /${relative}')!
	}
	return added
}

pub fn bundle_x11(arch string, desktop string, graphics string, auditor string, dest string, prepared string) ! {
	base := real(desktop)!
	full := real(graphics)!
	output := output_path(dest)
	require(!within(output, base) && !within(output, full), 'put sidecar output outside both clients')!
	require(!exists(output), 'output already exists: ${output}')!
	for client in [base, full] { run([auditor, arch, client])! }
	common := client_packages(base)!
	combined := client_packages(full)!
	require('vinix-release-desktop' in common && 'vinix-release-x11' !in common
		&& 'vinix-release-x11' in combined && combined.len > common.len,
		'expected desktop and desktop-plus-X11 package roots')!
	for name, version in common {
		require(combined[name] == version, 'expected desktop and desktop-plus-X11 package roots')!
	}
	full_root := os.join_path(full, 'root')
	paths := overlay_paths(os.join_path(base, 'root'), full_root)!
	for path in release_commands {
		require(path in paths && os.is_executable(os.join_path(full_root, path)), 'sidecar is missing executable /${path}')!
	}
	suffix := if arch == 'x86_64' { 'amd64' } else { 'arm64' }
	name := 'vinix-x11-${suffix}.tar.gz'
	work := temp_at(os.dir(output), '.sidecar')!
	defer { os.rmdir_all(work) or {} }
	staging := os.join_path(work, 'sidecar')
	os.mkdir(staging, mode: 0o755)!
	archive := os.join_path(staging, name)
	if prepared != '' { os.cp(os.join_path(prepared, name), archive)! }
	bundle_payload(full_root, paths, archive, prepared != '')!
	checksum := receipt([name], staging)!
	if prepared != '' {
		require(os.read_file(os.join_path(prepared, name + '.sha256'))! == checksum, 'prepared X11 archive checksum differs')!
	}
	write_new(archive + '.sha256', checksum)!
	os.rename(staging, output)!
}
