import os
import portlib
import rand
import strconv

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn blocks_and_entries(tree string) !(i64, int) {
	usage := portlib.command(['du', '-sB1', '--', tree])!.fields()
	portlib.require(usage.len > 0, 'du returned no size for ${tree}')!
	count := portlib.command(['find', tree, '-printf', '.'])!.len
	return strconv.parse_int(usage[0], 10, 64)!, count
}

fn e2fs(name string) string {
	return os.find_abs_path_of_executable(name) or { '/usr/sbin/' + name }
}

fn prepare(options portlib.Args, input string, work string, fixture string, arch string) !(string, string) {
	disk_dir := if options.has('disk-directory') {
		os.real_path(options.value('disk-directory'))
	} else {
		work
	}
	portlib.require(input != '/' && !portlib.within(work, input) && !portlib.within(disk_dir, input),
		'use a separate package root and a new worker output directory')!
	os.mkdir(work)!
	seed := os.join_path(work, 'seed')
	os.mkdir_all(os.join_path(seed, 'bin'))!
	portlib.run(['cp', '-p', os.join_path(input, 'bin/busybox'), os.join_path(seed, 'bin/busybox')])!
	identity := 'vinix-ports-${rand.uuid_v4()}\n'
	os.write_file(os.join_path(seed, '.vinix-image-id'), identity)!
	disk := os.join_path(disk_dir, 'root.ext2')
	temp := portlib.temp_at(work, '.root')!
	defer { os.rmdir_all(temp) or {} }
	root := os.join_path(temp, 'root')
	mode := if options.has('link-inputs') { ['-al'] } else { ['-a', '--reflink=auto'] }
	portlib.run(['cp', ...mode, input, root])!
	for name in ['dev', 'proc', 'tmp', 'run'] { portlib.guest_dir(root, name)! }
	os.chmod(os.join_path(root, 'tmp'), 0o1777)!
	desktop := options.has('desktop-init')
	launcher := if desktop { 'usr/libexec/vinix-version-check' } else { 'etc/inittab' }
	portlib.write_new(os.join_path(root, '.vinix-image-id'), identity)!
	template := '#!/bin/sh\nIFS= read -r volume_id </.vinix-image-id || exit 1\necho "VPAC DISK ROOT $volume_id"\n'
	portlib.write_new(os.join_path(root, 'userland-check.sh'), template + os.read_file(fixture)!)!
	console := if arch == 'aarch64' { '/dev/console' } else { '/dev/com1' }
	command := 'exec /bin/sh /userland-check.sh >${console} 2>&1'
	launch := os.join_path(root, launcher)
	portlib.guest_dir(root, os.dir(launcher))!
	if portlib.exists(launch) {
		portlib.require(desktop && !os.is_link(launch) && os.is_file(launch), 'fixture would overwrite /${launcher}')!
		os.rm(launch)!
	}
	if desktop {
		portlib.write_new(launch, '#!/bin/sh\n${command}\n')!
		os.chmod(launch, 0o755)!
	} else {
		portlib.write_new(launch, "::sysinit:/bin/sh -c '${command}'\n")!
	}
	mut usage, mut entries := blocks_and_entries(root)!
	if options.has('space-for') {
		bytes, count := blocks_and_entries(os.real_path(options.value('space-for')))!
		usage += bytes
		entries += count
	}
	mib := i64(1024 * 1024)
	size := (usage * 5 / 4 + 65 * mib - 1) / mib * mib
	inodes := if entries * 2 > 4096 { entries * 2 } else { 4096 }
	portlib.write_new(disk, '')!
	portlib.run(['truncate', '-s', size.str(), '--', disk])!
	log := os.join_path(work, 'format.log')
	portlib.logged(log, ['fakeroot', '--', 'sh', '-ec', 'chown -Rh 0:0 "$1"; shift; exec "$@"',
		'disk-root', root, e2fs('mke2fs'), '-q', '-F', '-t', 'ext2', '-b', '4096', '-I', '128',
		'-N', inodes.str(), '-O',
		'filetype,sparse_super,^has_journal,^resize_inode,^dir_index,^extent,^64bit,^metadata_csum',
		'-d', root, disk])!
	output := portlib.command([e2fs('e2fsck'), '-fn', disk])!
	mut file := os.open_append(log)!
	defer { file.close() }
	file.write_string(output)!
	actual := debugfs('cat /.vinix-image-id', disk, log)!
	portlib.require(actual == identity, 'ext2 disk identity differs from the boot seed')!
	stat := debugfs('stat /bin/busybox', disk, log)!
	lines := stat.split_into_lines().filter(it.starts_with('User:'))
	fields := if lines.len == 1 { lines[0].fields() } else { []string{} }
	portlib.require(fields.len >= 4 && fields[1] == '0' && fields[3] == '0', 'packaged BusyBox on ext2 must be owned by root')!
	return seed, disk
}

fn debugfs(query string, disk string, log string) !string {
	return portlib.command(['sh', '-ec', 'log=$1; shift; exec "$@" 2>> "$log"', 'disk-debug', log,
		e2fs('debugfs'), '-R', query, disk])
}

fn run() ! {
	options := portlib.args(os.args[1..], 'disk-root.v ARCH ROOT FIXTURE ISO BOOT WORK [--desktop-init] [--space-for DIR] [--link-inputs] [--disk-directory DIR]', 6, 6, [
		'desktop-init',
		'link-inputs',
	], ['space-for', 'disk-directory'])!
	arch := portlib.architecture(options.pos[0])!
	paths := options.pos[1..].map(portlib.output_path(it))
	root, fixture, iso, boot, work := paths[0], paths[1], paths[2], paths[3], paths[4]
	seed, disk := prepare(options, root, work, fixture, arch)!
	mode := if arch == 'aarch64' { '--aarch64-disk-fixture' } else { '--disk-fixture' }
	boot_log := os.join_path(work, 'boot.log')
	portlib.logged(boot_log, [boot, seed, iso, os.join_path(work, 'guest'), mode, fixture, disk])!
	mut text := ''
	for path in [os.join_path(work, 'format.log'), boot_log, os.join_path(work, 'guest/serial.log'),
		disk, fixture] {
		text += '${portlib.sha(path)!}  ${path}\n'
	}
	portlib.write_new(os.join_path(work, 'receipts.sha256'), text)!
}
