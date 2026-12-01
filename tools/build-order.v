// Order packages by dependencies in a signed feed or native Vile recipes.
module main

import os
import portlib
import strings

struct Dependency {
	name    string
	op      string
	version string
}

fn requirement(spec string) !Dependency {
	index := spec.index_any('<>=')
	i := if index < 0 { spec.len } else { index }
	name := spec[..i]
	portlib.require(name != '' && name.fields().len == 1 && name.fields()[0] == name, 'invalid dependency expression ${spec}')!
	if i == spec.len { return Dependency{name, '', ''} }
	mut n := i + 1
	if spec[i] != 61 && n < spec.len && spec[n] == 61 { n++ }
	version := spec[n..]
	portlib.require(version != '' && !version.contains_any('<>= \t\r\n'), 'invalid dependency expression ${spec}')!
	return Dependency{name, spec[i..n], version}
}

fn (d Dependency) matches(version string) !bool {
	if d.op == '' { return true }
	if version == '' { return false }
	cmp := portlib.version_compare(version, d.version)!
	return match d.op {
		'=' { cmp == 0 }
		'<' { cmp < 0 }
		'>' { cmp > 0 }
		'<=' { cmp <= 0 }
		'>=' { cmp >= 0 }
		else { false }
	}
}

struct Package {
	name    string
	version string
	source  string
	info    map[string][]string
}

fn feed_records(directory string, arch string) ![]Package {
	mut packages := []Package{}
	for row in portlib.tsv(os.join_path(directory, 'packages.tsv'))! {
		filename := row['archive']
		portlib.require(portlib.basename_ok(filename), 'invalid archive name ${filename}')!
		path := os.join_path(directory, arch, filename)
		portlib.require(portlib.sha(path)! == row['sha256'], 'checksum mismatch for ${path}')!
		info := portlib.metadata(portlib.command(['bsdtar', '-xOf', path, '.PKGINFO'])!)
		portlib.require(info['pkgname'] == [row['name']] && info['pkgver'] == [row['version']]
			&& info['arch'] in [[arch], ['any']], 'invalid metadata for ${path}')!
		packages << Package{row['name'], row['version'], '', info}
	}
	return packages
}

fn recipe_records(directory string, arch string, extra []string) ![]Package {
	mut recipes := []string{}
	for item in os.ls(directory)! {
		path := os.join_path(directory, item, 'PKGBUILD.vile')
		if os.is_file(path) { recipes << path }
	}
	recipes.sort()
	recipes << extra
	reader := os.join_path(portlib.root, 'tools', 'recipe-metadata.vile')
	aliases := {
		'depends':      'depend'
		'makedepends':  'makedepend'
		'checkdepends': 'checkdepend'
	}
	mut packages := []Package{}
	for recipe in recipes {
		env := portlib.env_args({
			'VINIX_RECIPE':     portlib.real(recipe)!
			'VPAC_TARGET_ARCH': arch
		})
		result := portlib.command([...env, 'vpac', '--recipe-run', reader, 'check']) or {
			return error('${recipe}: vpac could not read the metadata:\n${err.msg()}')
		}
		mut info := map[string][]string{}
		for line in result.split_into_lines() {
			key, value := line.split_once('\t') or { return error('${recipe}: invalid metadata: ${line}') }
			info[aliases[key] or { key }] << value
		}
		portlib.require(info['arch'].len > 0 && info['pkgname'].len > 0, 'missing architecture or package name in ${recipe}')!
		if arch !in info['arch'] && 'any' !in info['arch'] { continue }
		portlib.require(info['pkgver'].len == 1 && info['pkgrel'].len == 1 && info['epoch'].len <= 1,
			'invalid version in ${recipe}')!
		epoch := info['epoch'][0] or { '0' }
		version := (if epoch == '0' { '' } else { epoch + ':' }) + info['pkgver'][0] + '-' + info['pkgrel'][0]
		for name in info['pkgname'] {
			packages << Package{name, version, os.file_name(os.dir(recipe)), info}
		}
	}
	return packages
}

struct Provider {
	name    string
	version string
}

fn plan() ! {
	a := portlib.args(os.args[1..], 'build-order ARCH SOURCE NEW_OUTPUT [--recipes] [--extra-recipe FILE]...', 3, 3,
		['recipes'], ['extra-recipe'])!
	arch := portlib.architecture(a.pos[0])!
	extra := a.options['extra-recipe']
	portlib.require(a.has('recipes') || extra.len == 0, '--extra-recipe requires --recipes')!
	rows := if a.has('recipes') {
		recipe_records(a.pos[1], arch, extra)!
	} else {
		feed_records(a.pos[1], arch)!
	}
	mut packages := map[string]Package{}
	mut providers := map[string][]Provider{}
	for pkg in rows {
		portlib.require(pkg.name !in packages, 'duplicate package ${pkg.name}')!
		packages[pkg.name] = pkg
		providers[pkg.name] << Provider{pkg.name, pkg.version}
		for alias in pkg.info['provides'] {
			dep := requirement(alias)!
			portlib.require(dep.op in ['', '='], 'invalid provides expression ${alias}')!
			providers[dep.name] << Provider{pkg.name, dep.version}
		}
	}
	portlib.require(packages.len > 0, 'no target packages')!
	mut needs := map[string][]string{}
	mut waiting := map[string]bool{}
	mut edges := []string{}
	for name in portlib.keys(packages) {
		for kind in ['checkdepend', 'depend', 'makedepend'] {
			for spec in packages[name].info[kind] {
				dep := requirement(spec)!
				mut choices := map[string]bool{}
				for candidate in providers[dep.name] {
					if dep.matches(candidate.version)! { choices[candidate.name] = true }
				}
				names := portlib.keys(choices)
				provider := if dep.name in choices {
					dep.name
				} else if names.len == 1 {
					names[0]
				} else {
					''
				}
				mut chosen := provider
				if provider == '' {
					waiting[name] = true
					chosen = if names.len == 0 { 'missing' } else { 'choose:' + names.join(',') }
				} else if provider != name && provider !in needs[name] {
					needs[name] << provider
				}
				edges << portlib.tsv_row([name, kind, spec, chosen])
			}
		}
	}
	edges.sort()
	mut stages := map[string]int{}
	mut level := 0
	mut remaining := portlib.keys(packages)
	for {
		mut ready := []string{}
		for name in remaining {
			if name !in waiting && needs[name].all(it in stages) { ready << name }
		}
		if ready.len == 0 { break }
		for name in ready { stages[name] = level }
		remaining = remaining.filter(it !in stages)
		level++
	}
	os.mkdir(a.pos[2])!
	portlib.write_new(os.join_path(a.pos[2], 'edges.tsv'), 'package\tkind\trequirement\tselected_provider\n' + edges.join(''))!
	mut output := strings.new_builder(4096)
	mut header := ['stage', 'package', 'version', 'depends_on', 'unresolved_packages']
	if a.has('recipes') { header << 'source_recipe' }
	output.write_string(portlib.tsv_row(header))
	names := portlib.keys(packages)
	for i in 0 .. level + 1 {
		for name in names {
			stage := stages[name] or { level }
			if stage != i { continue }
			mut deps := needs[name].clone()
			deps.sort()
			pkg := packages[name]
			mut fields := [if stage == level { 'pending' } else { stage.str() }, name, pkg.version,
				deps.join(','), deps.filter(it !in stages).join(',')]
			if a.has('recipes') { fields << pkg.source }
			output.write_string(portlib.tsv_row(fields))
		}
	}
	portlib.write_new(os.join_path(a.pos[2], 'order.tsv'), output.str())!
	println('${arch}: ordered ${stages.len} of ${packages.len} packages in ${level} stages')
	portlib.require(remaining.len == 0, 'unresolved providers or cycles: ${remaining.join(', ')}; see edges.tsv')!
}

fn main() {
	plan() or {
		eprintln(err)
		exit(1)
	}
}
