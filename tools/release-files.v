import crypto.sha1
import crypto.sha256
import encoding.base64
import os
import portlib

struct Entry {
	kind    string
	content string
	sha1    string
}

fn archive_name(name string) !string {
	path := os.norm_path(name)
	portlib.require(!path.starts_with('/') && path != '..' && !path.starts_with('../'), 'path outside archive: ${name}')!
	return path
}

fn members(path string, apk bool) !map[string]Entry {
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut entries := map[string]Entry{}
	mut links := map[string]string{}
	mut block := []u8{len: 1024 * 1024}
	for {
		member, found := archive.next()!
		if !found { break }
		name := archive_name(member.name)!
		if apk && name.starts_with('.') && !name.contains('/') { continue }
		if member.regular() {
			mut strong := sha256.new()
			mut weak := sha1.new()
			for {
				n := archive.read(mut block)!
				if n == 0 { break }
				strong.write(block[..n])!
				weak.write(block[..n])!
			}
			entries[name] = Entry{'file', strong.sum([]u8{}).hex(), weak.sum([]u8{}).hex()}
		} else if member.symlink() {
			entries[name] = Entry{'symlink', member.link, sha1.hexhash(member.link)}
		} else if member.hardlink != '' {
			links[name] = archive_name(member.hardlink)!
		}
	}
	for name, target in links {
		mut seen := {
			name: true
		}
		mut resolved := target
		for (resolved in links) {
			portlib.require(resolved !in seen, 'cyclic hard link in ${path}: ${name}')!
			seen[resolved] = true
			resolved = links[resolved]
		}
		entries[name] = entries[resolved] or { return error('unresolved hard link in ${path}: ${name}') }
	}
	return entries
}

fn miniroot(installed string) !map[string]map[string]Entry {
	mut packages := map[string]map[string]Entry{}
	for record in os.read_file(installed)!.trim_space().split('\n\n') {
		mut files := map[string]Entry{}
		mut fields := map[string]string{}
		mut directory := ''
		mut path := ''
		for line in record.split_into_lines() {
			key, value := line.split_once(':') or { return error('invalid APK installed record') }
			match key {
				'F' { directory = value }
				'R' {
					path = archive_name(os.join_path(directory, value))!
					files[path] = Entry{}
				}
				'Z' {
					if value.starts_with('Q1') {
						hash := base64.decode(value[2..])
						portlib.require(path != '' && base64.encode(hash) == value[2..], 'invalid APK installed checksum')!
						files[path] = Entry{ sha1: hash.hex() }
					}
				}
				'P', 'V' { fields[key] = value }
				else {}
			}
		}
		packages[fields['P'] + '\t' + fields['V']] = files.clone()
	}
	return packages
}

fn cached_apk(row map[string]string, cache string) !string {
	repo := row['repository']
	branch := if repo.starts_with('v3.') { repo } else { 'v3.21/' + repo }
	arch := row['arch']
	file := row['binary'] + '-' + row['version'] + '.apk'
	portlib.require(branch.split('/').all(portlib.basename_ok(it)) && portlib.basename_ok(arch) && portlib.basename_ok(file),
		'invalid APK repository path')!
	relative := '${branch}/${arch}/${file}'
	path := os.join_path(cache, relative)
	if !os.is_file(path) {
		os.mkdir_all(os.dir(path))!
		partial := path + '.partial'
		portlib.run(['curl', '-fsSL', '--retry', '2', '--connect-timeout', '15', '--max-time',
			'180', '-o', partial, 'https://dl-cdn.alpinelinux.org/alpine/' + relative])!
		os.rename(partial, path)!
	}
	return path
}

fn resolved_member(files map[string]Entry, original string) ?Entry {
	mut path := original
	mut seen := map[string]bool{}
	for (path in files && path !in seen) {
		seen[path] = true
		entry := files[path]
		if entry.kind != 'symlink' { return entry }
		path = os.norm_path(portlib.resolve_from('/' + os.dir(path), entry.content)).trim_left('/')
	}
	return none
}

fn main() {
	code := run() or {
		eprintln(err)
		exit(1)
	}
	exit(code)
}

struct Relocation {
	layer string
	path  string
}

fn load(row map[string]string, base map[string]map[string]Entry, installed string, cache string) !(map[string]Entry, string) {
	if row['repository'] == 'minirootfs' {
		key := row['binary'] + '\t' + row['version']
		portlib.require(key in base, 'installed APK record is missing')!
		return base[key].clone(), portlib.sha(installed)!
	}
	path := cached_apk(row, cache)!
	return members(path, true)!, portlib.sha(path)!
}

fn run() !int {
	options := portlib.args(os.args[1..], 'release-files.v INVENTORY INSTALLED INITRAMFS SIDECAR CACHE OUTPUT', 6, 6, [], [])!
	inventory, installed, image, sidecar, cache, out := options.pos[0], options.pos[1], options.pos[2], options.pos[3], options.pos[4], options.pos[5]
	os.mkdir_all(out)!
	published := {
		'image':   members(image, false)!
		'sidecar': members(sidecar, false)!
	}
	mut relocated := map[string][]Relocation{}
	for layer in ['image', 'sidecar'] {
		for path, entry in published[layer] {
			file := os.base(path)
			if entry.kind == 'file' && file.contains('.so') {
				relocated[file + '\t' + entry.content] << Relocation{layer, path}
			}
		}
	}
	base := miniroot(installed)!
	mut detail := new_report(out, 'package-files.tsv', ['binary', 'version', 'repository', 'layer',
		'candidate_path', 'published_path', 'comparison'])!
	defer { detail.close() }
	stats := ['exact', 'materialized_link', 'relocated_library', 'different', 'unavailable']
	mut summary := new_report(out, 'packages.tsv', ['binary', 'version', 'origin', 'repository',
		'profiles', 'input_sha256', 'input_files', ...stats])!
	defer { summary.close() }
	mut errors := 0
	for row in portlib.tsv(inventory)! {
		name, version, repo := row['binary'], row['version'], row['repository']
		prefix := [name, version, repo]
		mut counts := map[string]int{}
		files, digest := load(row, base, installed, cache) or {
			println('${name} ${version}: ${err}')
			counts['unavailable'] = 1
			errors++
			map[string]Entry{}, ''
		}
		for path, candidate in files {
			for layer in ['image', 'sidecar'] {
				present := published[layer][path] or { continue }
				exact := if repo == 'minirootfs' {
					candidate.sha1 == present.sha1
				} else {
					candidate == present
				}
				mut status := if exact { 'exact' } else { 'different' }
				if !exact && repo != 'minirootfs' && candidate.kind == 'symlink' && present.kind == 'file' {
					if target := resolved_member(files, path) {
						if target == present { status = 'materialized_link' }
					}
				}
				detail.write_string(portlib.tsv_row([...prefix, layer, path, path, status]))!
				counts[status]++
			}
			if repo != 'minirootfs' && candidate.kind == 'file' {
				for item in relocated[os.base(path) + '\t' + candidate.content] {
					if path == item.path { continue }
					detail.write_string(portlib.tsv_row([...prefix, item.layer, path, item.path,
						'relocated_library']))!
					counts['relocated_library']++
				}
			}
		}
		summary.write_string(portlib.tsv_row([name, version, row['source'], repo, row['profiles'],
			digest, files.len.str(), ...stats.map(counts[it].str())]))!
		summary.flush()
		detail.flush()
	}
	return int(errors != 0)
}

fn new_report(output string, name string, columns []string) !os.File {
	path := os.join_path(output, name)
	portlib.write_new(path, portlib.tsv_row(columns))!
	return os.open_append(path)
}
