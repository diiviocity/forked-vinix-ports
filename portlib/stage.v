module portlib

import os
import strings

const native_reserved = ['.vinix-image-id', 'etc/alpine-release', 'etc/apk', 'lib/apk', 'sbin/apk',
	'usr/bin/apk', 'usr/sbin/apk', 'etc/vpac.d', 'var/lib/vpac', 'var/lib/vinix/repository']

pub fn exists(path string) bool { return os.exists(path) || os.is_link(path) }

pub fn guest_dir(root_dir string, relative string) !string {
	reject_symlink(root_dir, relative)!
	mut path := root_dir
	for part in relative.split('/') {
		path = os.join_path(path, part)
		if !os.is_dir(path) {
			os.mkdir(path)!
			os.chmod(path, 0o755)!
		}
	}
	return path
}

pub fn client_packages(client string) !map[string]string {
	dir := os.join_path(client, 'db/local')
	mut installed := map[string]string{}
	for record in os.ls(dir)! {
		path := os.join_path(dir, record, 'desc')
		if !os.is_file(path) { continue }
		fields := desc(os.read_file(path)!)
		name := fields['NAME']
		require(name != '' && fields['VERSION'] != '' && name !in installed, 'invalid installed record: ${path}')!
		installed[name] = fields['VERSION']
	}
	return installed
}

fn native_link_target(relative string, link string) ! {
	mut depth := if link.starts_with('/') { 0 } else { relative.count('/') }
	for part in link.split('/') {
		match part {
			'', '.' { continue }
			'..' { depth-- }
			else { depth++ }
		}
		require(depth >= 0, 'native link leaves the guest root: /${relative}')!
	}
}

struct Link {
	path   string
	digest string
}

fn native_walk(source string, root_dir string, sub string, seed_roots []string, mut links map[string]Link, mut inventory strings.Builder) ! {
	mut entries := os.ls(os.join_path(source, sub))!
	entries.sort()
	for name in entries {
		relative := if sub == '' { name } else { sub + '/' + name }
		require(!native_reserved.any(within(relative, it)), 'native layer touches a reserved path: /${relative}')!
		origin := os.join_path(source, relative)
		target := os.join_path(root_dir, relative)
		info := os.lstat(origin)!
		entry_type := info.mode & 0o170000
		directory := entry_type == 0o040000
		for seed in seed_roots {
			seeded := os.join_path(seed, relative)
			require(!exists(seeded) || (directory && !os.is_link(seeded) && os.is_dir(seeded)), "native layer conflicts with the seed client's /${relative}")!
		}
		present := exists(target)
		if directory {
			require(!present || (!os.is_link(target) && os.is_dir(target)), 'native directory shadows a staged file: /${relative}')!
			if !present { os.mkdir(target)! }
			native_walk(source, root_dir, relative, seed_roots, mut links, mut inventory)!
			if !present {
				os.chmod(target, int(info.mode) & 0o7777)!
				command(['touch', '-r', origin, target])!
			}
			continue
		}
		require(!present, 'native file shadows a staged path: /${relative}')!
		match entry_type {
			0o120000 {
				link := command(['readlink', '-n', '--', origin])!
				native_link_target(relative, link)!
				os.symlink(link, target)!
				inventory.write_string(tsv_row([relative, 'link', '', link]))
			}
			0o100000 {
				key := '${info.dev}:${info.inode}'
				digest := if prior := links[key] {
					command(['ln', '--', prior.path, target])!
					prior.digest
				} else {
					command(['cp', '-p', '--', origin, target])!
					hash := sha(target)!
					if info.nlink > 1 { links[key] = Link{target, hash} }
					hash
				}
				file_mode := int(info.mode) & 0o7777
				inventory.write_string(tsv_row([relative, 'file', '${file_mode:04o}', digest]))
			}
			else { return error('unsupported native file type: /${relative}') }
		}
	}
}

pub fn native_layer(source string, root_dir string, seed_roots []string) !string {
	mut inventory := strings.new_builder(4096)
	inventory.write_string(tsv_row(['path', 'type', 'mode', 'sha256_or_link']))
	mut links := map[string]Link{}
	native_walk(source, root_dir, '', seed_roots, mut links, mut inventory)!
	return inventory.str()
}

fn repository_copy(repo string, dest string, name string) !string {
	require(basename_ok(name), 'invalid repository filename ${name}')!
	source := os.join_path(repo, name)
	require(os.dir(os.real_path(source)) == repo && os.is_file(source), 'missing or external repository file: ${name}')!
	target := os.join_path(dest, name)
	require(!exists(target), 'duplicate repository filename: ${name}')!
	os.cp(source, target)!
	os.chmod(target, 0o644)!
	return target
}

fn verify_signed(path string, ring string, home string) ! {
	command(['gpgv', '--homedir', home, '--keyring', ring, path + '.sig', path])!
}

pub fn snapshot(repo string, dest string, ring string, arch string, coverage_path string) !map[string]string {
	coverage := if coverage_path == '' {
		map[string]map[string]string{}
	} else {
		named(tsv(coverage_path)!, 'package')!
	}
	home := tmp('vinix-verify')!
	defer { os.rmdir_all(home) or {} }
	for index in ['vinix.db', 'vinix.files'] {
		file := repository_copy(repo, dest, index)!
		repository_copy(repo, dest, index + '.sig')!
		verify_signed(file, ring, home)!
	}
	database := open_archive(os.join_path(dest, 'vinix.db'))!
	defer { database.close() }
	mut indexed := map[string]string{}
	for {
		entry, available := database.next()!
		if !available { break }
		if !entry.regular() || os.base(entry.name) != 'desc' { continue }
		fields := desc(database.text(entry.size)!)
		name := fields['NAME']
		version := fields['VERSION']
		machine := fields['ARCH']
		filename := fields['FILENAME']
		digest := fields['SHA256SUM']
		require(name != '' && version != '' && name !in indexed && machine in [arch, 'any']
			&& filename == '${name}-${version}-${machine}.pkg.tar.zst' && digest_ok(digest), 'invalid database record for ${name}')!
		if coverage_path != '' {
			row := coverage[name]
			require(row['status'] == 'verified' && row['version'] == version
				&& os.base(row['archive']) == filename && row['archive_sha256'] == digest,
				'signed seed package differs from verified release archives: ${name}')!
		}
		path := repository_copy(repo, dest, filename)!
		repository_copy(repo, dest, filename + '.sig')!
		require(sha(path)! == digest, 'archive differs from signed index: ${filename}')!
		verify_signed(path, ring, home)!
		indexed[name] = version
	}
	require(indexed.len > 0, 'empty signed package index')!
	return indexed
}
