import os
import portlib

struct Interface {
	name    string
	symbols map[string]bool
}

fn elf_interface(path string, arch string) !Interface {
	report := portlib.command(['readelf', '-W', '-h', '-d', '--dyn-syms', path])!.split_into_lines().map(it.trim_space())
	machine := if arch == 'aarch64' { 'AArch64' } else { 'Advanced Micro Devices X86-64' }
	portlib.require(report.any(it.starts_with('Machine:') && it.all_after(':').trim_space() == machine), 'unexpected ELF target in ${path}')!
	names := portlib.elf_tag(report.join('\n'), 'SONAME')
	portlib.require(names.len <= 1, 'multiple SONAME entries in ${path}')!
	mut exports := map[string]bool{}
	for line in report {
		fields := line.fields()
		if !portlib.column_symbol(fields) || fields[4] !in ['GLOBAL', 'WEAK', 'UNIQUE']
			|| fields[5] !in ['DEFAULT', 'PROTECTED'] || fields[6] in ['UND', 'ABS'] {
			continue
		}
		kind := if fields[3] == 'IFUNC' { 'FUNC' } else { fields[3] }
		size := if kind in ['OBJECT', 'TLS'] { fields[2] } else { '' }
		exports[[fields[7], kind, size].join('\t')] = true
	}
	portlib.require(exports.len > 0, 'no exported dynamic symbols in ${path}')!
	return Interface{if names.len == 1 { names[0] } else { '' }, exports}
}

struct Library {
	package string
	name    string
}

fn main() {
	code := run() or {
		eprintln(err)
		exit(1)
	}
	exit(code)
}

fn run() !int {
	options := portlib.args(portlib.grouped(os.args[1..], ['library'], 3)!, 'library-upgrades.v ARCH CLIENT AUDITOR INITRAMFS OUTPUT SHA256 (--library PACKAGE PATH SONAME | --system-providers REPORT)', 6, 6, [], [
		'library',
		'system-providers',
	])!
	arch := portlib.architecture(options.pos[0])!
	client, auditor, init, out, digest := options.pos[1], options.pos[2], options.pos[3], options.pos[4], options.pos[5]
	all := options.has('system-providers')
	portlib.require(all != options.has('library'), 'supply --library or --system-providers')!
	portlib.require(portlib.sha(init)! == digest, 'release initramfs checksum mismatch')!
	portlib.run([auditor, arch, client])!
	root := portlib.real(os.join_path(client, 'root'))!
	owners := portlib.package_owners(client)!
	mut expected := map[string]Library{}
	for value in options.options['library'] {
		fields := value.split('\x00')
		portlib.require(fields.len == 3 && fields[1] !in expected, 'each release path must occur only once')!
		expected[fields[1]] = Library{fields[0], fields[2]}
	}
	temp := portlib.tmp('vinix-library')!
	defer { os.rmdir_all(temp) or {} }
	reference := os.join_path(temp, 'reference')
	archive := portlib.open_archive(init)!
	defer { archive.close() }
	mut results := map[string][]string{}
	mut coverage := map[string][]string{}
	mut installed := map[string]Interface{}
	mut incompatible := false
	for {
		entry, found := archive.next()!
		if !found { break }
		path := entry.name.trim_string_left('./')
		if all {
			base := os.base(path)
			if !entry.regular() || os.dir(path) !in ['lib', 'usr/lib'] || (!base.ends_with('.so') && !base.contains('.so.')) {
				continue
			}
		} else if path !in expected {
			continue
		}
		portlib.require(entry.regular() && path !in coverage, 'expected one regular release library at ${path}')!
		magic := archive.read_bytes(4)!
		if all && !portlib.is_elf(magic) { continue }
		archive.extract(reference, magic)!
		old := elf_interface(reference, arch)!
		if all && old.name == '' {
			coverage[path] = ['', '', 'no SONAME']
			continue
		}
		mut package := expected[path].package
		name := if all { old.name } else { expected[path].name }
		portlib.require(portlib.basename_ok(name) && old.name == name, '${path}: expected ${name}, found ${old.name}')!
		alias := os.join_path(os.dir(path), name)
		owner := owners[alias]
		if all {
			if owner == '' {
				coverage[path] = [name, '', 'provider absent']
				continue
			}
			package = owner
		}
		current := portlib.real(os.join_path(root, alias))!
		portlib.require(current != root && portlib.within(current, root), 'shared library resolves outside the audited root')!
		relative := current[root.len + 1..]
		portlib.require(package == owner && package == owners[relative], '${package} must own both ${alias} and ${relative}')!
		if current !in installed { installed[current] = elf_interface(current, arch)! }
		new := installed[current]
		portlib.require(new.name == name, '${relative}: expected ${name}, found ${new.name}')!
		missing := portlib.keys(old.symbols).filter(it !in new.symbols)
		incompatible = incompatible || missing.len > 0
		results[path] = [package, name, relative, old.symbols.len.str(), new.symbols.len.str(),
			missing.len.str(), missing.map(it.all_before('\t')).join(',')]
		coverage[path] = [name, package, if missing.len > 0 {
			'missing exports'
		} else {
			'compared'
		}]
	}
	portlib.require(portlib.keys(expected).all(it in results), 'missing release libraries: ${portlib.keys(expected).filter(it !in results)}')!
	if all {
		portlib.require(coverage.len > 0, 'no release system libraries found')!
		write_table(options.value('system-providers'), ['release_path', 'soname', 'installed_owner',
			'status'], coverage)!
	}
	write_table(out, ['release_path', 'package', 'soname', 'installed_path', 'old_exports',
		'new_exports', 'missing_count', 'missing_symbols'], results)!
	return if incompatible {
		1
	} else if coverage.len > results.len {
		2
	} else {
		0
	}
}

fn write_table(path string, fields []string, rows map[string][]string) ! {
	mut text := portlib.tsv_row(fields)
	for name in portlib.keys(rows) { text += portlib.tsv_row([name, ...rows[name]]) }
	portlib.write_new(path, text)!
}
