import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'stage-image.v ARCH CLIENT REPO OUTPUT AUDITOR FINGERPRINT [--native-layer DIR] [--release TAG] [--seed-client DIR] [--archive-coverage TSV] [--initramfs | --initramfs-only]', 6, 6, [
		'initramfs',
		'initramfs-only',
	], ['native-layer', 'release', 'seed-client', 'archive-coverage'])!
	arch := portlib.architecture(options.pos[0])!
	client := portlib.real(options.pos[1])!
	repo := portlib.real(options.pos[2])!
	output := portlib.output_path(options.pos[3])
	pin := portlib.fingerprint(options.pos[5])!
	archive_only := options.has('initramfs-only')
	portlib.require(!archive_only || !options.has('initramfs'), 'use only one initramfs option')!
	native := if options.has('native-layer') {
		portlib.real(options.value('native-layer'))!
	} else {
		''
	}
	portlib.require(native == '' || os.is_dir(native), 'expected a staging directory for the native layer')!
	portlib.require(![client, repo, native].any(it != '' && portlib.within(output, it)), 'put image output outside its input directories')!
	os.mkdir(output)!
	audit := portlib.command([options.pos[4], arch, client])!
	os.write_file(os.join_path(output, 'audited-root.log'), audit)!
	staging := portlib.temp_at(output, '.image')!
	defer { os.rmdir_all(staging) or {} }
	root := os.join_path(staging, 'image')
	package_root := os.join_path(client, 'root')
	portlib.require(os.is_dir(package_root) && !os.is_link(package_root),
		'expected an installed client root directory: ${package_root}')!
	mode := if archive_only && os.stat(package_root)!.dev == os.stat(staging)!.dev {
		['-al']
	} else {
		['-a', '--reflink=auto']
	}
	portlib.run(['cp', ...mode, package_root, root])!
	portlib.seed_keyring(root, pin)!
	package_dir := portlib.guest_dir(root, 'var/lib/vinix/repository/${arch}')!
	portlib.require(os.ls(package_dir)!.len == 0, 'seed repository directory is already populated')!
	index := portlib.snapshot(os.join_path(repo, arch), package_dir,
		os.join_path(root, 'usr/share/vpac/keyrings/vinix.gpg'), arch, options.value('archive-coverage'))!
	for seed in [client, ...options.options['seed-client']] {
		installed := portlib.client_packages(seed)!
		portlib.require(installed.len > 0, 'client has no package records at ${seed}/db/local')!
		for name, version in installed {
			portlib.require(index[name] == version, 'installed package missing from seed at its exact version: ${name}')!
		}
	}
	db := portlib.guest_dir(root, 'var/lib/vpac')!
	portlib.require(os.ls(db)!.len == 0, 'package database directory is already populated')!
	local := os.join_path(db, 'local')
	portlib.run(['cp', '-a', os.join_path(client, 'db/local'), local])!
	os.chmod(local, 0o755)!
	os.chmod(os.join_path(local, 'ALPM_DB_VERSION'), 0o644)!
	sync := portlib.guest_dir(root, 'var/lib/vpac/sync')!
	for name in ['vinix.db', 'vinix.db.sig'] {
		target := os.join_path(sync, name)
		os.cp(os.join_path(package_dir, name), target)!
		os.chmod(target, 0o644)!
	}
	if native != '' {
		seeds := options.options['seed-client'].map(os.join_path(it, 'root'))
		os.write_file(os.join_path(staging, 'native-layer.tsv'), portlib.native_layer(native, root, seeds)!)!
	}
	if options.value('release') != '' {
		target := os.join_path(portlib.guest_dir(root, 'etc')!, 'vinix-release')
		portlib.write_new(target, options.value('release') + '\n')!
		os.chmod(target, 0o644)!
	}
	if archive_only || options.has('initramfs') {
		portlib.require(!portlib.exists(os.join_path(root, '.vinix-image-id')), 'the ISO builder assigns the image identity')!
		portlib.run(['tar', '--format=ustar', '--sort=name', '--numeric-owner', '--owner=0', '--group=0',
			'-cf', os.join_path(staging, 'initramfs.tar'), '-C', root, '.'])!
	}
	for name in ['native-layer.tsv', 'initramfs.tar'] {
		path := os.join_path(staging, name)
		if os.exists(path) { os.rename(path, os.join_path(output, name))! }
	}
	if !archive_only { os.rename(root, os.join_path(output, 'root'))! }
	print(audit)
	println('staged ${index.len} signed seed packages and the installed database')
}
