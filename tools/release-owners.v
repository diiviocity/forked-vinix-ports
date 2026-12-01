import os
import portlib
import strings

const source_owners = {
	'alpine-base':       ['vinix-release']
	'alpine-baselayout': ['vinix-filesystem', 'vinix-accounts', 'netbase']
	'alpine-keys':       ['vinix-keyring']
	'apk-tools':         ['vpac']
	'hwdata':            ['hwdata-pci']
	'llvm17':            ['llvm17-libs']
	'llvm19':            ['llvm19-libs']
	'mpc1':              ['mpc']
	'mpfr4':             ['mpfr']
	'openssh':           ['openssh-client']
	'pax-utils':         ['scanelf']
}

const binary_owners = {
	'ca-certificates-bundle': ['ca-certificates-bundle']
	'glu-dev':                ['glu-headers']
	'libatomic':              ['gcc-libs']
	'libelf':                 ['libelf']
	'libgcc':                 ['gcc-libs']
	'libgomp':                ['gcc-libs']
	'libstdc++':              ['gcc-libs']
	'libuuid':                ['libuuid']
	'musl-utils':             ['musl-utils']
	'ssl_client':             ['ssl-client']
	'mesa-dev':               ['mesa', 'mesa-platform-headers', 'mesa-gallium-sdk']
	'mesa-dri-gallium':       ['mesa']
	'mesa-osmesa':            ['mesa-gallium-sdk']
	'mesa-xatracker':         ['mesa-gallium-sdk']
}

const library_relocations = {
	'llvm17\tusr/lib/libLLVM-17.0.6.so':      'usr/lib/libLLVM-17.so'
	'pcre2\tusr/lib/libpcre2-8.so.0.12.0':    'usr/lib/libpcre2-8.so.0'
	'pcre2\tusr/lib/libpcre2-posix.so.3.0.5': 'usr/lib/libpcre2-posix.so.3'
	'zlib\tusr/lib/libz.so.1.3.2':            'usr/lib/libz.so.1'
}

fn providers(row map[string]string, path string) []string {
	origin := row['origin']
	if row['binary'] == 'ca-certificates' {
		if path == '' { return ['ca-certificates', 'ca-certificates-bundle'] }
		if os.dir(path) == 'usr/share/ca-certificates/mozilla' && path.ends_with('.crt') {
			return ['ca-certificates-bundle']
		}
	}
	if origin == 'alpine-baselayout' {
		if path == '' { return [...source_owners[origin], 'vinix-release'] }
		if path == 'etc/motd' { return ['vinix-release'] }
	}
	if origin == 'mesa' && row['repository'] == 'v3.20/main' { return ['mesa-glx-legacy'] }
	if binary := binary_owners[row['binary']] { return binary }
	if source := source_owners[origin] { return source }
	return [origin]
}

fn unversion(value string, separator string) string {
	index := value.last_index(separator) or { return value }
	return value[..index]
}

fn relocated(row map[string]string, path string, arch string, versions map[string]string) string {
	origin := row['origin']
	if origin == 'zsh' && origin in versions {
		old := unversion(row['version'], '-r')
		new := unversion(versions[origin], '-')
		if path == 'bin/zsh-${old}' { return 'bin/zsh-${new}' }
		for base in ['usr/share/zsh', 'usr/lib/zsh'] {
			prefix := '${base}/${old}/'
			if path.starts_with(prefix) {
				mut suffix := path[prefix.len..]
				if base == 'usr/share/zsh' && old == '5.9' && new == '5.9.2' {
					suffix = match suffix {
						'functions/Completion/Linux/_pmap' { 'functions/Completion/Unix/_pmap' }
						'functions/Completion/Linux/_chcon' {
							'functions/Completion/Linux/_selinux'
						}
						else { suffix }
					}
				}
				return '${base}/${new}/${suffix}'
			}
		}
	}
	if origin in ['font-misc-misc', 'font-cursor-misc', 'font-alias'] && path.starts_with('usr/share/fonts/misc/') {
		return 'usr/share/fonts/X11/misc/' + path['usr/share/fonts/misc/'.len..]
	}
	if origin == 'ncurses' && path.starts_with('etc/terminfo/') {
		return 'usr/share/terminfo/' + path['etc/terminfo/'.len..]
	}
	old := '${arch}-alpine-linux-musl'
	new := '${arch}-linux-musl'
	if origin == 'binutils' && path.starts_with('usr/${old}/') {
		return 'usr/${new}/' + path['usr/${old}/'.len..]
	}
	if origin == 'gcc' {
		if path == 'usr/lib/gcc/${old}/${unversion(row['version'], '-r')}/libgomp.spec' {
			return 'usr/lib/libgomp.spec'
		}
		for dir in ['usr/lib/gcc', 'usr/libexec/gcc'] {
			prefix := '${dir}/${old}/'
			if path.starts_with(prefix) { return '${dir}/${new}/' + path[prefix.len..] }
		}
		prefix := 'usr/bin/${old}-'
		if path.starts_with(prefix) {
			driver := path[prefix.len..]
			if driver == 'cc' { return 'usr/bin/cc' }
			if driver != '' && !driver.contains('/') { return 'usr/bin/${new}-${driver}' }
		}
	}
	return library_relocations[origin + '\t' + path]
}

fn replacement(row map[string]string, path string) []string {
	binary := row['binary']
	if binary == 'alpine-keys' && path.ends_with('.rsa.pub') && (path.starts_with('etc/apk/keys/') || path.starts_with('usr/share/apk/keys/')) {
		return ['usr/share/vpac/keyrings/vinix.gpg', 'vinix-keyring', 'repository trust']
	}
	return match binary + '\t' + path {
		'alpine-release\tetc/alpine-release' {
			['etc/os-release', 'vinix-release', 'operating system identity']
		}
		'apk-tools\tsbin/apk' { ['usr/bin/vpac', 'vpac', 'package management'] }
		'musl-dev\tusr/include/bits/posix.h' {
			['usr/include/unistd.h', 'musl', 'POSIX LP64/OFF64 feature macros']
		}
		'ca-certificates\tetc/apk/protected_paths.d/ca-certificates.list' {
			['usr/sbin/update-ca-certificates', 'ca-certificates',
				'regeneration of CA bundle and hash links']
		}
		'alpine-baselayout-data\tetc/inittab' {
			['sbin/init', 'vinix-desktop-init', 'default desktop startup']
		}
		else { []string{} }
	}
}

fn next_check(row map[string]string, state map[string]int, installed []string, client bool) string {
	if row['unavailable'].int() != 0 { return 'obtain and compare original source input' }
	if state.len == 0 {
		if row['different'].int() != 0 {
			return 'review changed published paths and identify their owner'
		}
		if row['profiles'] == 'x11-index-dependency' {
			return 'check whether native X11 builds require this index dependency'
		}
		return 'verify as a build or staging input'
	}
	if !client { return 'install and audit the target packages' }
	if row['origin'] in ['alpine-keys', 'apk-tools'] {
		return 'verify the Vinix trust and package-management replacements in the image'
	}
	if installed.len == 0 { return 'build and install the expected packages' }
	if state['unowned'] + state['other_owner'] > 0 {
		return 'resolve missing paths, alternate owners and intentional replacements'
	}
	return 'verify the package behavior in the release image'
}

fn components(row map[string]string) []string {
	return [row['binary'], row['version'], row['repository']]
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'release-owners.v ARCH COMPARISON OUTPUT [--client CLIENT --auditor AUDITOR] [--require-owner PATH=PACKAGE]', 3, 3, [], [
		'client',
		'auditor',
		'require-owner',
	])!
	arch := portlib.architecture(options.pos[0])!
	comparison, output := options.pos[1], options.pos[2]
	client := options.value('client')
	auditor := options.value('auditor')
	portlib.require((client == '') == (auditor == ''), '--client and --auditor must be used together')!
	portlib.require(client != '' || !options.has('require-owner'), '--require-owner needs an installed client')!
	mut versions := map[string]string{}
	mut owners := map[string]string{}
	mut audit := ''
	if client != '' {
		audit = portlib.command([auditor, arch, client])!
		versions = portlib.client_packages(client)!
		dir := os.join_path(client, 'db/local')
		for entry in os.ls(dir)! {
			path := os.join_path(dir, entry)
			desc := os.join_path(path, 'desc')
			if !os.is_file(desc) { continue }
			name := portlib.desc(os.read_file(desc)!)['NAME']
			for file in portlib.desc(os.read_file(os.join_path(path, 'files'))!)['FILES'].split_into_lines() {
				if file.ends_with('/') { continue }
				portlib.require(file !in owners, 'multiple owners for ${file}')!
				owners[file] = name
			}
		}
	}
	mut needed := portlib.tsv_row(['path', 'owner', 'version'])
	for item in options.options['require-owner'] {
		split := item.last_index('=') or { return error('expected PATH=PACKAGE') }
		path := item[..split].trim_left('/')
		owner := item[split + 1..]
		portlib.require(path != '' && owner != '', 'expected PATH=PACKAGE')!
		actual := owners[path]
		portlib.require(actual == owner, '${arch}: /${path} belongs to ${if actual == '' {
			'no package'
		} else {
			actual
		}}, expected ${owner}')!
		needed += portlib.tsv_row([path, owner, versions[owner]])
	}
	os.mkdir(output)!
	if audit != '' { os.write_file(os.join_path(output, 'installed-root.log'), audit)! }
	if options.has('require-owner') {
		portlib.write_new(os.join_path(output, 'required-owners.tsv'), needed)!
	}
	packages := portlib.tsv(os.join_path(comparison, 'packages.tsv'))!
	mut lookup := map[string]map[string]string{}
	for row in packages { lookup[components(row).join('\t')] = row.clone() }
	mut states := map[string]map[string]int{}
	mut seen := map[string]bool{}
	mut moved := []string{}
	mut replaced := []string{}
	mut paths := strings.new_builder(4096)
	paths.write_string(portlib.tsv_row(['binary', 'version', 'repository', 'layer', 'published_path',
		'original_comparison', 'candidate_path', 'installed_owner', 'ownership']))
	for row in portlib.tsv(os.join_path(comparison, 'package-files.tsv'))! {
		id := components(row)
		key := id.join('\t')
		portlib.require(key in lookup, 'missing package entry for ${key}')!
		package := lookup[key]
		path, layer := row['published_path'], row['layer']
		owner := owners[path]
		expected := providers(package, path)
		status := if client == '' {
			'unmeasured'
		} else if owner == '' {
			'unowned'
		} else if owner in expected {
			'expected_owner'
		} else {
			'other_owner'
		}
		paths.write_string(portlib.tsv_row([...id, layer, path, row['comparison'],
			row['candidate_path'], owner, status]))
		observation := key + '\t' + layer + '\t' + path
		if row['comparison'] == 'different' || observation in seen { continue }
		seen[observation] = true
		states[key][status]++
		if status == 'unowned' {
			target := relocated(package, path, arch, versions)
			if target != '' && owners[target] in expected {
				moved << portlib.tsv_row([...id, layer, path, target, owners[target]])
			}
			change := replacement(package, path)
			if change.len > 0 {
				replaced << portlib.tsv_row([...id, layer, path, change[0], change[1],
					owners[change[0]], change[2]])
			}
		}
	}
	moved.sort()
	replaced.sort()
	portlib.write_new(os.join_path(output, 'paths.tsv'), paths.str())!
	portlib.write_new(os.join_path(output, 'relocations.tsv'), portlib.tsv_row([
		'binary',
		'version',
		'repository',
		'layer',
		'published_path',
		'installed_path',
		'owner',
	]) + moved.join(''))!
	portlib.write_new(os.join_path(output, 'replacements.tsv'), portlib.tsv_row([
		'binary',
		'version',
		'repository',
		'layer',
		'published_path',
		'native_path',
		'expected_owner',
		'installed_owner',
		'function',
	]) + replaced.join(''))!
	mut summary := strings.new_builder(4096)
	stats := ['expected_owner', 'other_owner', 'unowned', 'unmeasured']
	summary.write_string(portlib.tsv_row(['binary', 'version', 'repository', 'origin', 'profiles',
		'expected_packages', 'installed_expected_packages', 'published_matching_paths', ...stats,
		'next_check']))
	for row in packages {
		id := components(row)
		expected := providers(row, '')
		mut installed := expected.filter(it in versions)
		installed.sort()
		state := states[id.join('\t')]
		mut count := 0
		for n in state.values() { count += n }
		summary.write_string(portlib.tsv_row([...id, row['origin'], row['profiles'],
			expected.join(','), installed.join(','), count.str(), ...stats.map(state[it].str()),
			next_check(row, state, installed, client != '')]))
	}
	portlib.write_new(os.join_path(output, 'packages.tsv'), summary.str())!
	println('${arch}: ${packages.len} release input rows, ${versions.len} installed packages, ${seen.len} matching input/layer/path observations')
}
