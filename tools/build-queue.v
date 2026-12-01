import os
import portlib
import strconv

const scratch_marker = '.vinix-build-queue'

struct Queue {
	arch    string
	recipes string
	work    string
	keys    string
	auditor string
	vpac    string
	lock    string
	reuse   []string
	reserve u64
	host    string
}

fn main() {
	code := run() or {
		eprintln(err)
		exit(1)
	}
	exit(code)
}

fn run() !int {
	options := portlib.args(os.args[1..], 'build-queue.v ARCH ORDER RECIPES WORK KEYS AUDITOR VPAC LOCK PACKAGES... [--reserve-mib N] [--reuse ARTIFACTS]', 9, -1, [], [
		'reserve-mib',
		'reuse',
	])!
	arch := portlib.architecture(options.pos[0])!
	paths := options.pos[1..8].map(portlib.output_path(it))
	work := paths[2]
	os.mkdir_all(work)!
	mut queue_lock := portlib.lock_exclusive(os.join_path(work, 'queue.lock'))!
	defer { queue_lock.close() }
	reserve := if options.has('reserve-mib') {
		strconv.parse_uint(options.value('reserve-mib'), 10, 64)!
	} else {
		u64(0)
	}
	host := portlib.command(['uname', '-m'])!.trim_space()
	queue := Queue{arch, paths[1], work, paths[3], paths[4], paths[5], paths[6], options.options['reuse'].map(os.real_path(it)), reserve, host}
	return queue.process(portlib.named(portlib.tsv(paths[0])!, 'package')!, options.pos[8..])
}

fn (q Queue) process(graph map[string]map[string]string, packages []string) !int {
	artifacts := os.join_path(q.work, 'artifacts')
	logs := os.join_path(q.work, 'logs')
	scratch := os.join_path(q.work, 'scratch')
	for dir in [artifacts, logs, scratch] { os.mkdir_all(dir)! }
	for entry in os.ls(scratch)! {
		old := os.join_path(scratch, entry)
		if !os.is_link(old) && os.is_dir(old) && os.is_file(os.join_path(old, scratch_marker)) {
			os.rmdir_all(old)!
		}
	}
	mut pending := []string{}
	mut required := map[string][]string{}
	mut reusable := map[string]bool{}
	for name in packages {
		if name in required { continue }
		pending << name
		deps := prerequisites(name, graph)!
		required[name] = deps
		reusable[name] = true
		for dep in deps { reusable[dep] = true }
	}
	mut recipes := map[string]map[string]string{}
	mut names := map[string]string{}
	for name, row in graph {
		recipe := if row['source_recipe'] == '' { name } else { row['source_recipe'] }
		portlib.require(portlib.basename_ok(recipe), '${name}: invalid source recipe directory ${recipe}')!
		names[name] = recipe
		recipes[recipe][name] = row['version']
	}
	for name in portlib.keys(reusable) {
		if q.reuse.len > 0 && !os.exists(os.join_path(artifacts, name + '.sha256')) {
			q.reuse_archive(artifacts, logs, name, graph[name]['version'], names[name])!
		}
	}
	mut failed := map[string]bool{}
	for pending.len > 0 {
		mut waiting := []string{}
		for name in pending {
			if name in failed { continue }
			receipt := os.join_path(artifacts, name + '.sha256')
			version := graph[name]['version']
			if os.is_file(receipt) {
				archive, digest := q.archive_from_receipt(receipt, name, version)!
				portlib.require(portlib.sha(archive)! == digest, '${name}: archive checksum mismatch')!
				continue
			}
			deps := required[name]
			receipts := deps.map(os.join_path(artifacts, it + '.sha256'))
			if !receipts.all(os.is_file(it)) {
				waiting << name
				continue
			}
			portlib.require(receipts.len > 0, '${name}: requires a bootstrap SDK')!
			for i, dep in deps { q.archive_from_receipt(receipts[i], dep, graph[dep]['version'])! }
			disk_usage := portlib.command(['df', '-Pm', '--', q.work])!.split_into_lines().last().fields()
			portlib.require(disk_usage.len >= 4 && strconv.parse_uint(disk_usage[3], 10, 64)! >= q.reserve,
				'build volume reached its configured free-space reserve')!
			recipe := names[name]
			println('Building ${recipe} ${version}')
			limit_receipt(os.join_path(logs, recipe + '-cgroup-before'))!
			q.build(scratch, recipe, recipes[recipe], receipts, logs, artifacts) or {
				for item in recipes[recipe].keys() { failed[item] = true }
				eprintln('Failed ${recipe}: ${err}. See ${logs}/${recipe}-build.log')
			}
			limit_receipt(os.join_path(logs, recipe + '-cgroup-after'))!
		}
		if pending == waiting { break }
		pending = waiting.clone()
	}
	for name in pending {
		missing := required[name].filter(!os.exists(os.join_path(artifacts, it + '.sha256')))
		println('${name} awaits ${missing.join(', ')}')
	}
	return if failed.len > 0 {
		1
	} else if pending.len > 0 {
		2
	} else {
		0
	}
}

fn prerequisites(name string, graph map[string]map[string]string) ![]string {
	mut found := map[string]bool{}
	mut todo := [name]
	for todo.len > 0 {
		package := todo.pop()
		row := (graph[package] or { return error('unresolved recipe ${package}, see edges.tsv') }).clone()
		portlib.require(row['stage'] != 'pending', 'unresolved recipe ${package}, see edges.tsv')!
		for dep in row['depends_on'].split(',') {
			if dep != '' && dep !in found {
				found[dep] = true
				todo << dep
			}
		}
	}
	portlib.require(name !in found, 'dependency cycle at ${name}')!
	return portlib.keys(found)
}

fn limit_receipt(path string) ! {
	if !os.is_file('/proc/self/cgroup') { return }
	for name in os.read_lines('/proc/self/cgroup')! {
		if !name.starts_with('0::') { continue }
		group := os.join_path('/sys/fs/cgroup', name[3..].trim_left('/'))
		mut contents := ''
		for field in ['cpu.max', 'memory.max', 'memory.peak', 'memory.events'] {
			input := os.join_path(group, field)
			if os.is_file(input) { contents += field + '\n' + os.read_file(input)! }
		}
		os.write_file(path, contents)!
	}
}

fn (q Queue) filename_matches(file string, name string, version string) bool {
	return file in ['${name}-${version}-${q.arch}.pkg.tar.zst', '${name}-${version}-any.pkg.tar.zst']
}

fn (q Queue) archive_from_receipt(path string, name string, version string) !(string, string) {
	archive, digest := portlib.receipt_archive(path)!
	portlib.require(q.filename_matches(os.base(archive), name, version), '${name}: receipt does not match source version ${version}')!
	return archive, digest
}

fn (q Queue) check_archive(path string, name string, version string) ! {
	fields := portlib.archive_metadata(path, '.PKGINFO')!
	machine := fields['arch']
	portlib.require(machine in [q.arch, 'any'] && fields['pkgname'] == name && fields['pkgver'] == version
		&& os.base(path) == '${name}-${version}-${machine}.pkg.tar.zst', '${name}: archive does not match the source plan')!
}

fn record_archive(artifacts string, name string, file string, digest string) ! {
	tmp := os.join_path(artifacts, name + '.new')
	os.write_file(tmp, '${digest}  ${file}\n')!
	os.rename(tmp, os.join_path(artifacts, name + '.sha256'))!
}

fn (q Queue) reusable_output(artifacts string, source string, digest string) !string {
	output := os.join_path(artifacts, os.base(source))
	if !os.exists(output) {
		os.link(source, output) or {
			portlib.require(os.stat(source)!.dev != os.stat(artifacts)!.dev, 'could not link reusable archive: ${err}')!
			work := portlib.temp_at(artifacts, '.reuse')!
			defer { os.rmdir_all(work) or {} }
			tmp := os.join_path(work, 'archive')
			os.cp(source, tmp)!
			portlib.require(portlib.sha(tmp)! == digest, 'reusable archive changed during copy')!
			os.link(tmp, output)!
		}
	}
	portlib.require(portlib.sha(output)! == digest, 'conflicting archive at ${output}')!
	return output
}

fn (q Queue) reuse_archive(artifacts string, logs string, name string, version string, recipe_name string) ! {
	recipe := os.join_path(q.recipes, recipe_name, 'PKGBUILD.vile')
	if !os.is_file(recipe) { return }
	mut choices := map[string]string{}
	mut expected := ''
	for pool in q.reuse {
		receipt := os.join_path(pool, name + '.sha256')
		if !os.is_file(receipt) { continue }
		path, digest := portlib.receipt_archive(receipt)!
		if !q.filename_matches(os.base(path), name, version) { continue }
		portlib.require(expected == '' || expected == digest, '${name}: distinct reuse archives for version ${version}')!
		expected = digest
		choices[path] = digest
	}
	if choices.len == 0 { return }
	recipe_hash := portlib.sha(recipe)!
	archives := portlib.keys(choices)
	for path in archives {
		portlib.require(portlib.sha(path)! == expected, '${name}: reusable archive checksum mismatch: ${path}')!
		q.check_archive(path, name, version)!
		info := portlib.archive_metadata(path, '.BUILDINFO')!
		portlib.require(info['pkgbuild_sha256sum'] == recipe_hash, '${name}: reusable archive uses different recipe bytes at version ${version}')!
	}
	source := archives[0]
	output := q.reusable_output(artifacts, source, expected)!
	q.pages(logs, name, output)!
	record_archive(artifacts, name, os.base(source), expected)!
	println('Reused ${name} ${version} from ${os.dir(source)}')
}

fn (q Queue) pages(logs string, name string, path string) ! {
	portlib.redirected([...portlib.tool('tests/archive-pages.v'), q.arch, path], os.join_path(logs, name + '-pages.tsv'))!
}

fn (q Queue) build(scratch string, recipe_name string, outputs map[string]string, receipts []string, logs string, artifacts string) ! {
	area := portlib.temp_at(scratch, recipe_name)!
	defer { os.rmdir_all(area) or {} }
	os.write_file(os.join_path(area, scratch_marker), '')!
	sdk := os.join_path(area, 'sdk')
	recipe := os.join_path(area, 'port')
	portlib.run(['cp', '-a', os.join_path(q.recipes, recipe_name), recipe])!
	mut sources := os.walk_ext(recipe, '', hidden: true)
	sources.sort()
	receipted := sources.filter(os.is_file(it)).map(it[recipe.len + 1..])
	os.write_file(os.join_path(logs, recipe_name + '-recipe.sha256'), portlib.receipt(receipted, recipe)!)!

	log := os.join_path(logs, recipe_name + '-build.log')
	mut feed := [...portlib.tool('tests/combined-feed.v'), q.arch, q.keys, q.auditor, sdk, ...receipts]
	if q.arch != q.host { feed << '--cross-sdk' }
	result := portlib.run_log(log, feed)
	for name in ['selection.tsv', 'audit.log', 'install.log', 'publish.log'] {
		path := os.join_path(sdk, name)
		if os.is_file(path) { os.cp(path, os.join_path(logs, recipe_name + '-sdk-' + name))! }
	}
	portlib.require(result == 0, 'combined-feed failed')!
	root := os.join_path(sdk, 'client/root')
	manifest := os.join_path(area, 'manifest')
	mut build := ['flock', q.lock, 'env', 'VPAC_TARGET_ARCH=${q.arch}', 'VPAC_MAKEPKG_ROOT=${root}',
		'VPAC_MAKEPKG_DB=${sdk}/client/db', 'VINIX_SYSROOT=${root}', 'PKG_CONFIG_SYSROOT_DIR=${root}',
		'PKG_CONFIG_LIBDIR=${root}/usr/lib/pkgconfig:${root}/usr/share/pkgconfig', q.vpac,
		'--native-build', os.join_path(recipe, 'PKGBUILD.vile'), manifest]
	if q.arch != q.host { build << '--target=${q.arch}' }
	portlib.require(portlib.append_log(log, build) == 0, 'vpac build failed')!
	mut archives := map[string]portlib.Package{}
	for path in os.read_lines(manifest)! {
		name := portlib.archive_metadata(path, '.PKGINFO')!['pkgname']
		portlib.require(name in outputs && name !in archives, '${recipe_name}: unexpected build output ${name}')!
		version := outputs[name]
		q.check_archive(path, name, version)!
		portlib.require(portlib.append_log(log, ['sh', '-ec', 'target=$1; shift; exec "$@" > "$target"',
			'vinix-pages', os.join_path(logs, name + '-pages.tsv'),
			...portlib.tool('tests/archive-pages.v'), q.arch, path]) == 0,
			'could not verify ELF pages in ${path}')!
		digest := portlib.sha(path)!
		out := os.join_path(artifacts, os.base(path))
		portlib.require(!os.exists(out) || portlib.sha(out)! == digest, '${name}: conflicting archive for version ${version}')!
		archives[name] = portlib.Package{ path: path, digest: digest, version: version }
	}
	missing := portlib.keys(outputs).filter(it !in archives)
	portlib.require(missing.len == 0, '${recipe_name}: missing build outputs ${missing}')!
	for archive in archives.values() {
		out := os.join_path(artifacts, os.base(archive.path))
		if !os.exists(out) { os.rename(archive.path, out)! }
	}
	for name, archive in archives {
		record_archive(artifacts, name, os.base(archive.path), archive.digest)!
	}
}
