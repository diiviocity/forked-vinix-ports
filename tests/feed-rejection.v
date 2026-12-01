import encoding.base64
import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn replace_signature(db string, package string, signature []u8) ! {
	folder := portlib.tmp('vinix-feed-tamper')!
	defer { os.rmdir_all(folder) or {} }
	portlib.run(['bsdtar', '-xf', db, '-C', folder])!
	mut total := 0
	for entry in os.ls(folder)! {
		path := os.join_path(folder, entry, 'desc')
		if !os.is_file(path) { continue }
		body := os.read_file(path)!
		if portlib.desc(body)['NAME'] != package { continue }
		mut lines := body.split('\n')
		for i, line in lines {
			if line == '%PGPSIG%' && i + 1 < lines.len && lines[i + 1] != '' {
				lines[i + 1] = base64.encode(signature)
				total++
			}
		}
		os.write_file(path, lines.join('\n'))!
	}
	portlib.require(total == 1, 'expected exactly one embedded package signature')!
	mut names := os.ls(folder)!
	names.sort()
	portlib.run(['bsdtar', '-czf', db, '-C', folder, '--', ...names])!
}

fn corrupt(path string) ! {
	mut file := os.open_file(path, 'r+')!
	defer { file.close() }
	position := os.file_size(path)
	portlib.require(position > 0, 'empty package archive')!
	original := file.read_bytes_at(1, position - 1)
	portlib.require(original.len == 1, 'missing last package byte')!
	file.write_to(position - 1, [original[0] ^ 1])!
}

fn run() ! {
	options := portlib.args(os.args[1..], 'feed-rejection.v KEYS REPO WORK ARCH PACKAGE', 5, 5, [], [])!
	keys, source, work := os.real_path(options.pos[0]), os.real_path(options.pos[1]), os.real_path(options.pos[2])
	arch := portlib.architecture(options.pos[3])!
	package := options.pos[4]
	os.mkdir(work)!
	packages := portlib.named(portlib.tsv(os.join_path(source, 'packages.tsv'))!, 'name')!
	candidates := portlib.keys(packages).filter(it != package)
	portlib.require(package in packages && candidates.len > 0, 'fixture requires the selected package and a donor')!
	archive, donor := packages[package]['archive'], packages[candidates[0]]['archive']
	portlib.require(portlib.basename_ok(archive) && portlib.basename_ok(donor), 'unexpected archive filename')!
	for name in ['control', 'database-signature', 'package-bytes', 'package-signature'] {
		repo := os.join_path(work, name)
		portlib.run(['cp', '-aL', source, repo])!
		dir := os.join_path(repo, arch)
		db := os.join_path(dir, 'vinix.db')
		sig := db + '.sig'
		match name {
			'database-signature' { os.cp(os.join_path(dir, 'vinix.files.sig'), sig)! }
			'package-bytes' { corrupt(os.join_path(dir, archive))! }
			'package-signature' {
				data := os.read_bytes(os.join_path(dir, donor + '.sig'))!
				os.write_file_array(os.join_path(dir, archive + '.sig'), data)!
				replace_signature(db, package, data)!
				signer := os.read_file(os.join_path(keys, 'signer.fingerprint'))!.trim_space()
				portlib.run(['gpg', '--homedir', os.join_path(keys, 'signing'), '--batch', '--yes',
					'--local-user', signer, '--output', sig, '--detach-sign', db])!
				portlib.run(['gpg', '--homedir', os.join_path(keys, 'verify'), '--batch', '--verify',
					sig, db])!
			}
			else {}
		}
		client := os.join_path(work, name + '-client')
		result := os.exec(['feed', 'install', keys, repo, arch, client, '--fakeroot', package])
		os.write_file(os.join_path(work, name + '.log'), result.output)!
		loc := os.join_path(client, 'db/local')
		records := os.ls(loc)!.filter(os.is_dir(os.join_path(loc, it)))
		if name == 'control' {
			portlib.require(result.exit_code == 0 && records.len > 0, 'pristine feed failed; see control.log')!
		} else {
			portlib.require(result.exit_code != 0 && records.len == 0 && os.ls(os.join_path(client, 'root'))!.len == 0,
				'${name} transaction did not reject cleanly')!
			body := result.output.to_lower()
			portlib.require(['invalid', 'corrupt', 'checksum mismatch', 'missing signature',
				'bad signature'].any(body.contains(it)),
				'${name} failed without an integrity diagnostic; see its log')!
		}
		println('${name} passed')
	}
}
