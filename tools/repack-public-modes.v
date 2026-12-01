import os
import portlib
import strconv

const dir_mode = '    run("find", string-append(pkgdir(), "/usr"), "-type", "d", "-exec", "chmod", "755", "{}", "+")'
const gcc_mode = '    run("find", string-append(pkgdir(), "/usr"), "-type", "f", "-exec", "chmod", "a+rX", "{}", "+")'
const xinit_mode = '    run("find", string-append(pkgdir(), "/etc"), string-append(pkgdir(), "/usr"),\n        "-type", "d", "-exec", "chmod", "755", "{}", "+")'
const revisions = {
	'binutils':         5
	'gcc':              3
	'freeglut':         2
	'xf86-video-fbdev': 2
	'xinit':            2
	'xorg-server':      2
}
const metadata_files = ['.PKGINFO', '.BUILDINFO', '.MTREE']

struct Entry {
	kind    string
	mode    int
	content string
}

fn revised_recipe(path string, name string) !string {
	original := os.read_file(path)!
	closing := '  })\n'
	portlib.require(original.ends_with(closing), '${path}: missing closing package function')!
	mut count := 0
	mut lines := original[..original.len - closing.len].split('\n')
	for i, line in lines {
		if line.starts_with('  #:pkgrel, ') && line.ends_with(',') {
			lines[i] = '  #:pkgrel, ${revisions[name]},'
			count++
		}
	}
	portlib.require(count == 1, '${path}: expected one package release')!
	mode_command := match name {
		'gcc' { gcc_mode }
		'xinit' { xinit_mode }
		else { dir_mode }
	}
	return lines.join('\n') + mode_command + '\n' + closing
}

fn package_entries(path string) !(map[string]Entry, map[string]string) {
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut payload := map[string]Entry{}
	mut metadata := map[string]string{}
	for {
		entry, found := archive.next()!
		if !found { break }
		name := entry.name.trim_right('/')
		portlib.require(name != '' && !name.starts_with('/') && '..' !in name.split('/')
			&& '.' !in name.split('/') && os.norm_path(name) == name && entry.uid == 0 && entry.gid == 0,
			'${path}: unexpected archived path or owner: ${entry.name}')!
		if name in metadata_files {
			portlib.require(entry.regular() && name !in metadata && entry.size <= 1024 * 1024, '${path}: unexpected metadata member ${name}')!
			metadata[name] = archive.text(entry.size)!
			continue
		}
		portlib.require(!name.starts_with('.') && name !in payload, '${path}: unsupported or duplicate package member ${name}')!
		kind, content := if entry.regular() {
			'file', archive.digest()!
		} else if entry.symlink() {
			'link', entry.link
		} else if entry.hardlink != '' {
			'hardlink', entry.hardlink
		} else if entry.directory() {
			'directory', ''
		} else {
			return error('${path}: unsupported entry type at ${name}')
		}
		payload[name] = Entry{kind, int(entry.mode & 0o7777), content}
	}
	portlib.require(metadata.len == metadata_files.len && payload.len > 0, '${path}: missing package metadata or payload')!
	return payload, metadata
}

fn public_mode(name string, path string, entry Entry) int {
	first := path.all_before('/')
	if name == 'gcc' {
		if first == 'usr' && entry.kind in ['file', 'hardlink'] {
			return entry.mode | 0o444 | if entry.mode & 0o111 != 0 { 0o111 } else { 0 }
		}
	} else if entry.kind == 'directory' && (first == 'usr' || (name == 'xinit' && first == 'etc')) {
		return 0o755
	}
	return entry.mode
}

fn replace_field(text string, name string, before string, after string) !string {
	prefix := name + ' = '
	mut lines := text.split('\n')
	portlib.require(text.ends_with('\n') && lines.filter(it.starts_with(prefix)) == [prefix + before],
		'expected exactly one ${name} field with value ${before}')!
	for i, line in lines {
		if line == prefix + before {
			lines[i] = prefix + after
			break
		}
	}
	return lines.join('\n')
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'repack-public-modes.v ARCH PACKAGE COVERAGE OLD_RECIPE RECIPE OUTPUT', 6, 6, [], [])!
	arch := portlib.architecture(options.pos[0])!
	name := options.pos[1]
	portlib.require(name in revisions, 'unsupported package: ${name}')!
	coverage, old_recipe, recipe, out := os.real_path(options.pos[2]), os.real_path(options.pos[3]), os.real_path(options.pos[4]), os.real_path(options.pos[5])
	rows := portlib.tsv(coverage)!.filter(it['package'] == name)
	portlib.require(rows.len == 1, '${name}: expected one coverage record')!
	row := rows[0]
	original := os.real_path(row['archive'])
	portlib.require(row['status'] == 'verified' && row['source_recipe'] == name, '${name}: missing verified source archive')!
	portlib.require(portlib.sha(original)! == row['archive_sha256'] && portlib.sha(old_recipe)! == row['recipe_sha256'],
		'${name}: original archive or recipe checksum changed')!
	portlib.require(os.read_file(recipe)! == revised_recipe(old_recipe, name)!, '${name}: recipe changes exceed the package release and permission fix')!
	old_version := row['version']
	at := old_version.last_index('-') or { return error('missing package release') }
	previous := strconv.atoi(old_version[at + 1..])!
	release := revisions[name]
	new_version := old_version[..at] + '-${release}'
	portlib.require(release > previous && os.base(original) == '${name}-${old_version}-${arch}.pkg.tar.zst',
		'${original}: archive architecture or package release mismatch')!
	before, metadata := package_entries(original)!
	mut info := metadata['.PKGINFO']
	mut build := metadata['.BUILDINFO']
	for field, value in {
		'pkgname': name
		'pkgbase': name
		'arch':    arch
	} {
		replace_field(info, field, value, value)!
	}
	for field, value in {
		'pkgname':   name
		'pkgbase':   name
		'pkgarch':   arch
		'buildtool': 'vpac'
	} {
		replace_field(build, field, value, value)!
	}
	info = replace_field(info, 'pkgver', old_version, new_version)!
	build = replace_field(build, 'pkgver', old_version, new_version)!
	build = replace_field(build, 'pkgbuild_sha256sum', row['recipe_sha256'], portlib.sha(recipe)!)!
	build += 'pkgsource_sha256sum = ${row['archive_sha256']}\npkgsource_pkgbuild_sha256sum = ${row['recipe_sha256']}\n'
	os.mkdir_all(out)!
	archive_name := '${name}-${new_version}-${arch}.pkg.tar.zst'
	target := os.join_path(out, archive_name)
	receipt := os.join_path(out, name + '.sha256')
	portlib.require(!portlib.exists(target) && !portlib.exists(receipt), '${name}: use a new output directory')!
	work := portlib.temp_at(out, '.' + name)!
	defer { os.rmdir_all(work) or {} }
	root := os.join_path(work, 'pkg')
	os.mkdir(root)!
	portlib.run(['bsdtar', '-xpf', original, '--no-same-owner', '-C', root])!
	mut expected := map[string]Entry{}
	mut changed := map[string]int{}
	mut top := map[string]bool{}
	for path, entry in before {
		mode := public_mode(name, path, entry)
		expected[path] = Entry{entry.kind, mode, entry.content}
		top[path.all_before('/')] = true
		if mode != entry.mode {
			path_on_disk := os.join_path(root, path)
			portlib.reject_symlink(root, path)!
			os.chmod(path_on_disk, mode)!
			changed[path] = mode
		}
	}
	os.write_file(os.join_path(root, '.PKGINFO'), info)!
	os.write_file(os.join_path(root, '.BUILDINFO'), build)!
	member_list := os.join_path(work, 'members')
	names := portlib.keys(top)
	os.write_file(member_list, ['.PKGINFO', '.BUILDINFO', ...names].join('\x00') + '\x00')!
	flags := ['--uid', '0', '--gid', '0', '--uname', 'root', '--gname', 'root', '-C', root, '--null',
		'-T', member_list]
	portlib.run(['bsdtar', '-czf', os.join_path(root, '.MTREE'), '--format=mtree',
		'--options=!all,use-set,type,uid,gid,mode,time,size,sha256,link', ...flags])!
	os.write_file(member_list, ['.PKGINFO', '.MTREE', '.BUILDINFO', ...names].join('\x00') + '\x00')!
	stage := os.join_path(work, archive_name)
	portlib.run(['bsdtar', '-cf', stage, '--zstd', '--format=pax', ...flags])!
	actual, written := package_entries(stage)!
	if actual != expected {
		mut mismatch := map[string]bool{}
		for path in [...actual.keys(), ...expected.keys()] {
			if actual[path] != expected[path] { mismatch[path] = true }
		}
		paths := portlib.keys(mismatch)
		return error('${name}: unexpected payload changes at ${paths[..if paths.len > 10 {
			10
		} else {
			paths.len
		}].join(', ')}')
	}
	portlib.require(written['.PKGINFO'] == info && written['.BUILDINFO'] == build, '${name}: unexpected package metadata changes')!
	receipt_tmp := os.join_path(work, os.base(receipt))
	os.write_file(receipt_tmp, portlib.receipt([archive_name], work)!)!
	os.link(stage, target)!
	os.link(receipt_tmp, receipt) or {
		os.rm(target) or {}
		return err
	}
	println('${name} ${new_version} ${arch}: verified ${expected.len} paths, ${changed.len} mode changes')
	for path in portlib.keys(changed) {
		println('${before[path].mode:04o}\t${changed[path]:04o}\t${path}')
	}
}
