import os
import portlib

struct Clients {
	work string
	base string
	full string
	out  string
}

fn installed(client string, name string, version string) ! {
	dir := os.join_path(client, 'db/local', '${name}-${version}')
	os.mkdir_all(dir)!
	os.write_file(os.join_path(dir, 'desc'), '%NAME%\n${name}\n\n%VERSION%\n${version}\n\n')!
}

fn fixture() !Clients {
	work := portlib.tmp('vinix-x11-test')!
	base := os.join_path(work, 'base')
	full := os.join_path(work, 'full')
	for client in [base, full] {
		installed(client, 'vinix-release-desktop', '1-1')!
		os.mkdir_all(os.join_path(client, 'root/usr/bin'))!
		os.write_file(os.join_path(client, 'root/usr/bin/pkg'), 'desktop package manager')!
	}
	installed(full, 'vinix-release-x11', '2-1')!
	for relative in portlib.release_commands {
		path := os.join_path(full, 'root', relative)
		os.write_file(path, relative)!
		os.chmod(path, 0o755)!
	}
	return Clients{work, base, full, os.join_path(work, 'output')}
}

fn (clients Clients) reject(out string, prepared string, phrase string) ! {
	portlib.bundle_x11('x86_64', clients.base, clients.full, '/bin/true', out, prepared) or {
		assert err.msg().contains(phrase)
		assert !os.exists(out)
		return
	}
	assert false, 'published an invalid X11 sidecar'
}

fn test_x11_overlay_and_prepared_archive() ! {
	clients := fixture()!
	defer { os.rmdir_all(clients.work) or {} }
	drivers := os.join_path(clients.full, 'root/usr/lib/dri')
	os.mkdir_all(drivers)!
	driver := os.join_path(drivers, 'swrast_dri.so')
	os.write_file(driver, 'software driver')!
	os.link(driver, os.join_path(drivers, 'kms_swrast_dri.so'))!
	os.symlink('swrast_dri.so', os.join_path(drivers, 'swrast.so'))!
	portlib.bundle_x11('aarch64', clients.base, clients.full, '/bin/true', clients.out, '')!
	name := 'vinix-x11-arm64.tar.gz'
	path := os.join_path(clients.out, name)
	assert os.read_file(path + '.sha256')! == portlib.receipt([name], clients.out)!
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut members := map[string]portlib.Member{}
	for {
		member, found := archive.next()!
		if !found { break }
		members[member.name.trim_right('/')] = member
	}
	for unused in ['./usr/bin/pkg', './usr/bin', './db'] {
		assert unused !in members
	}
	server := members['./usr/bin/Xvfb']
	assert server.uid == 0 && server.gid == 0 && server.mode & 0o7777 == 0o755
	assert members['./usr/lib/dri/swrast.so'].link == 'swrast_dri.so'
	assert members['./usr/lib/dri/swrast_dri.so'].hardlink == './usr/lib/dri/kms_swrast_dri.so'
	reused := os.join_path(clients.work, 'reused')
	portlib.bundle_x11('aarch64', clients.base, clients.full, '/bin/true', reused, clients.out)!
	assert portlib.sha(os.join_path(reused, name))! == portlib.sha(path)!
}

fn test_x11_sidecar_rejects_mutated_base_missing_commands_and_stale_prepared_data() ! {
	clients := fixture()!
	defer { os.rmdir_all(clients.work) or {} }
	base_file := os.join_path(clients.full, 'root/usr/bin/pkg')
	os.write_file(base_file, 'replaced package manager')!
	clients.reject(clients.out, '', 'changed /usr/bin/pkg')!
	os.write_file(base_file, 'desktop package manager')!
	glx := os.join_path(clients.full, 'root/usr/bin/Xvfb-glx')
	os.rm(glx)!
	clients.reject(clients.out, '', 'missing executable /usr/bin/Xvfb-glx')!
	os.write_file(glx, 'usr/bin/Xvfb-glx')!
	os.chmod(glx, 0o755)!
	portlib.bundle_x11('x86_64', clients.base, clients.full, '/bin/true', clients.out, '')!
	sum := os.join_path(clients.out, 'vinix-x11-amd64.tar.gz.sha256')
	good := os.read_file(sum)!
	os.write_file(sum, '0'.repeat(64) + good[64..])!
	reused := os.join_path(clients.work, 'reused')
	clients.reject(reused, clients.out, 'archive checksum differs')!
	os.write_file(sum, good)!
	clock := os.join_path(clients.work, 'clock')
	portlib.run(['cp', '-p', glx, clock])!
	os.write_file(glx, 'x'.repeat(int(os.file_size(glx))))!
	portlib.run(['touch', '-r', clock, glx])!
	clients.reject(reused, clients.out, 'archive differs from the audited overlay')!
}
