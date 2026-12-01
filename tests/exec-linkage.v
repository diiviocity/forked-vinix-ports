import os
import portlib
import strings

fn main() {
	code := run() or {
		eprintln(err)
		exit(1)
	}
	exit(code)
}

fn release_probe(arch string, root string, proot string, parameters []string) !int {
	portlib.require(parameters.len == 3, 'expected release archive, SHA-256 and report')!
	path, checksum, out := parameters[0], parameters[1], parameters[2]
	portlib.require(portlib.sha(path)! == checksum, 'release archive checksum mismatch')!
	temp := portlib.tmp('vinix-exec-linkage')!
	defer { os.rmdir_all(temp) or {} }
	program := os.join_path(temp, 'program')
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	loader := '/lib/ld-musl-${arch}.so.1'
	mut rows := []string{}
	mut passed := 0
	for {
		entry, found := archive.next()!
		if !found { break }
		if !entry.regular() { continue }
		magic := archive.read_bytes(4)!
		if !portlib.is_elf(magic) { continue }
		archive.extract(program, magic)!
		os.chmod(program, 0o755)!
		elf := portlib.elf_interpreter(program)!
		if elf.path == '' { continue }
		name := entry.name.trim_string_left('./')
		portlib.require(!os.is_abs_path(name) && '..' !in name.split('/') && !name.contains_any(':!'),
			'invalid guest bind path: ${name}')!
		if elf.path != loader {
			rows << portlib.tsv_row([name, 'other interpreter', elf.path])
			continue
		}
		status, diagnostic := probe([proot, '-r', root, '-w', '/', '-b', '${program}:/${name}!',
			loader, '--list', '/' + name])!
		if status == 0 { passed++ }
		result := if status == 0 {
			'relocated'
		} else if elf.kind == 2 && diagnostic.contains('Not a valid dynamic program') {
			'requires direct execution'
		} else {
			'failed'
		}
		rows << portlib.tsv_row([name, result, diagnostic])
	}
	portlib.require(rows.len > 0, 'release contained no executable with an interpreter')!
	rows.sort()
	portlib.write_new(out, portlib.tsv_row(['release_path', 'status', 'diagnostic']) + rows.join(''))!
	println('Relocated ${passed} of ${rows.len} original ${arch} executables')
	return int(passed != rows.len)
}

fn probe(args []string) !(int, string) {
	work := portlib.tmp('vinix-exec-probe')!
	defer { os.rmdir_all(work) or {} }
	stderr := os.join_path(work, 'stderr')
	code := os.exec(['sh', '-ec', 'report=$1; shift; exec "$@" > /dev/null 2>"$report"', 'vinix-linkage',
		stderr, ...args]).exit_code
	return code, os.read_lines(stderr)!.join(' | ')
}

fn run() !int {
	options := portlib.args(portlib.grouped(os.args[1..], ['release'], 3)!, 'exec-linkage.v ARCH CLIENT AUDITOR [--fixture FILE] [--proot BIN] [--fixed-address-report FILE] [--release ARCHIVE SHA256 REPORT]', 3, 3, [], [
		'fixture',
		'proot',
		'release',
		'fixed-address-report',
	])!
	arch := portlib.architecture(options.pos[0])!
	client := os.real_path(options.pos[1])
	auditor := os.real_path(options.pos[2])
	fixture := options.value('fixture')
	proot := options.value('proot')
	fixed_report := options.value('fixed-address-report')
	portlib.require(fixture != '' || proot != '', 'supply --fixture or --proot')!
	if proot != '' {
		portlib.require(arch == portlib.command(['uname', '-m'])!.trim_space(),
			'use the Vinix guest fixture for a foreign architecture')!
	}
	portlib.run([auditor, arch, client])!
	root := os.join_path(client, 'root')
	if options.has('release') {
		portlib.require(proot != '' && fixture == '' && fixed_report == '', '--release requires --proot and an independent report path')!
		return release_probe(arch, root, proot, options.value('release').split('\x00'))
	}
	loader := '/lib/ld-musl-${arch}.so.1'
	mut files := []string{}
	portlib.walk_regular(root, '', mut files)!
	files.sort()
	mut entries := []string{}
	mut fixed := []string{}
	for relative in files {
		path := os.join_path(root, relative)
		elf := portlib.elf_interpreter(path)!
		if elf.path == '' { continue }
		portlib.require(elf.path == loader, 'unexpected interpreter ${elf.path} in ${path}')!
		if elf.kind == 2 && fixed_report != '' {
			fixed << '/' + relative
		} else {
			entries << '/' + relative
		}
	}
	portlib.require(entries.len > 0, 'root has no dynamically linked executables')!
	if fixed_report != '' {
		portlib.write_new(fixed_report, fixed.map(it + '\n').join(''))!
		println('${fixed.len} fixed-address executables require direct execution')
	}
	if fixture != '' {
		mut output := strings.new_builder(4096)
		output.write_string("#!/bin/sh\nset -eu\nexport LC_ALL=C\nunset LD_LIBRARY_PATH LD_PRELOAD\ntrap '/sbin/poweroff -f' EXIT\n")
		for path in entries {
			output.write_string('${loader} --list ${portlib.os_quote(path)} >/dev/null\n')
		}
		output.write_string("echo 'Relocated ${entries.len} Vinix executables'\necho 'VPAC FIXTURE GUEST PASS'\n")
		portlib.write_new(fixture, output.str())!
	}
	if proot != '' {
		for path in entries {
			code, diagnostic := probe([proot, '-r', root, '-w', '/', loader, '--list', path])!
			portlib.require(code == 0, '${path}: musl exited ${code}\n${diagnostic}')!
			println(path)
		}
		println('Relocated ${entries.len} ${arch} executables in the signed root')
	}
	return 0
}
