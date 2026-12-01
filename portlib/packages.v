module portlib

import os
import encoding.binary

pub struct Package {
pub:
	path    string
	digest  string
	version string
}

pub fn receipt_archive(receipt_path string) !(string, string) {
	parts := os.read_file(receipt_path)!.fields()
	require(parts.len == 2 && digest_ok(parts[0]) && basename_ok(parts[1]), 'invalid archive receipt: ${receipt_path}')!
	return os.join_path(os.dir(receipt_path), parts[1]), parts[0]
}

pub fn archive_metadata(archive string, member string) !map[string]string {
	data := command(['bsdtar', '-xOf', archive, member])!
	mut fields := map[string]string{}
	for line in data.split_into_lines() {
		key, value := line.split_once(' = ') or { continue }
		fields[key] = value
	}
	return fields
}

fn archive_candidates(source string, arch string) ![]Package {
	mut entries := []Package{}
	if os.is_dir(source) || source.ends_with('.sha256') {
		mut receipts := if os.is_dir(source) {
			os.ls(source)!.filter(it.ends_with('.sha256')).map(os.join_path(source, it))
		} else {
			[source]
		}
		receipts.sort()
		for path in receipts {
			for line in os.read_lines(path)! {
				fields := line.fields()
				require(fields.len >= 2, 'invalid receipt at ${path}')!
				filename := line.trim_space()[fields[0].len..].trim_space()
				if !filename.ends_with('.pkg.tar.zst') { continue }
				require(basename_ok(filename), 'expected a package basename in ${path}')!
				entries << Package{os.join_path(os.dir(path), filename), fields[0], ''}
			}
		}
	} else {
		for row in tsv(source)! {
			name := row['archive']
			require(basename_ok(name), 'invalid package name in ${source}')!
			if row['arch'] !in [arch, 'any'] { continue }
			base := os.dir(source)
			path := os.join_path(base, arch, name)
			if row['arch'] == 'any' && !os.is_file(path) {
				mut found := false
				for sibling in os.ls(base)! {
					path_in_sibling := os.join_path(base, sibling, name)
					if os.is_file(path_in_sibling) {
						entries << Package{path_in_sibling, row['sha256'], ''}
						found = true
					}
				}
				require(found, 'missing architecture-independent package ${name}')!
			} else {
				entries << Package{path, row['sha256'], ''}
			}
		}
	}
	return entries
}

fn package_character(ch u8) bool { return alphanumeric(ch) || ch in [u8(64), 46, 95, 43] }

pub fn collect_packages(sources []string, arch string) !map[string]Package {
	mut selected := map[string]Package{}
	for source in sources {
		for entry in archive_candidates(source, arch)! {
			file := os.base(entry.path)
			if !file.ends_with('-${arch}.pkg.tar.zst') && !file.ends_with('-any.pkg.tar.zst') {
				continue
			}
			require(sha(entry.path)! == entry.digest, 'checksum mismatch for ${entry.path}')!
			fields := archive_metadata(entry.path, '.PKGINFO')!
			name := fields['pkgname']
			version := fields['pkgver']
			machine := fields['arch']
			require(machine in ['any', arch] && name != '' && package_character(name[0])
				&& name.bytes().all(package_character(it) || it == 45), 'invalid target package metadata: ${entry.path}')!
			require(file == '${name}-${version}-${machine}.pkg.tar.zst', 'archive filename does not match its metadata: ${entry.path}')!
			if old := selected[name] {
				order := version_compare(version, old.version)!
				require(order != 0 || old.digest == entry.digest, 'distinct archives have the same ${name} version ${version}')!
				if order <= 0 { continue }
			}
			selected[name] = Package{entry.path, entry.digest, version}
		}
	}
	require(selected.len > 0, 'no packages with checksums for this architecture')!
	return selected
}

fn elf_page_check(archive Archive, size i64, arch string) !(string, bool) {
	header := archive.read_bytes(64)!
	if header.len < 4 || header[..4] != [u8(127), 69, 76, 70] { return '', false }
	require(header.len == 64 && header[4..7] == [u8(2), 1, 1], 'invalid ELF64 little-endian header')!
	machine := if arch == 'aarch64' { 183 } else { 62 }
	page := if arch == 'aarch64' { u64(16384) } else { u64(4096) }
	kind := binary.little_endian_u16(header[16..])
	target := binary.little_endian_u16(header[18..])
	require(target == machine, 'unexpected ELF machine ${target}')!
	if kind == 1 { return '', false }
	require(kind in [u16(2), 3], 'unexpected ELF type ${kind}')!
	offset := binary.little_endian_u64(header[32..])
	stride := binary.little_endian_u16(header[54..])
	count := binary.little_endian_u16(header[56..])
	require(stride == 56 && count > 0 && offset >= 64 && offset <= u64(size)
		&& u64(stride) * count <= u64(size) - offset, 'invalid program header table')!
	mut remaining := offset - 64
	for remaining > 0 {
		n := int(if remaining > 65536 { u64(65536) } else { remaining })
		buf := archive.read_bytes(n)!
		require(buf.len > 0, 'truncated data before the program headers')!
		remaining -= u64(buf.len)
	}
	mut loads := 0
	for i in 0 .. int(count) {
		record := archive.read_bytes(56)!
		require(record.len == 56, 'truncated program header')!
		if binary.little_endian_u32(record) != 1 { continue }
		off := binary.little_endian_u64(record[8..])
		addr := binary.little_endian_u64(record[16..])
		filesz := binary.little_endian_u64(record[32..])
		memsz := binary.little_endian_u64(record[40..])
		require(filesz <= memsz && off <= u64(size) && filesz <= u64(size) - off, 'invalid PT_LOAD ${i}')!
		if memsz > 0 {
			loads++
			if off % page != addr % page {
				return 'PT_LOAD ${i}, offset 0x${off:x}, vaddr 0x${addr:x}, page ${page}', true
			}
		}
	}
	require(loads > 0, 'ELF lacks a nonempty PT_LOAD')!
	return '', true
}

pub fn archive_pages(arch string, paths []string, inventory bool) !int {
	print(tsv_row(['archive', 'member', 'result', 'detail']))
	mut incompatible := 0
	for path in paths {
		mut total := 0
		mut failed := 0
		archive := open_archive(path)!
		defer { archive.close() }
		for {
			entry, found := archive.next()!
			if !found { break }
			if !entry.regular() { continue }
			reason, checked := elf_page_check(archive, entry.size, arch) or {
				return error('${path}:${entry.name}: ${err}')
			}
			if !checked { continue }
			total++
			if reason != '' { failed++ }
			print(tsv_row([os.base(path), entry.name,
				if reason == '' { 'compatible' } else { 'incompatible' }, reason]))
		}
		print(tsv_row([os.base(path), '', 'summary',
			'${failed} incompatible of ${total} executables and DSOs']))
		incompatible += failed
	}
	return int(incompatible > 0 && !inventory)
}
