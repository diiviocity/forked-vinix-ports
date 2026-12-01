// Publish the verified runtime closure of a source plan.
module main

import os
import portlib

fn publish() ! {
	a := portlib.args(os.args[1..], 'release-feed ARCH WORKSPACE PLAN COVERAGE KEYS NEW_REPO ROOT... [--dependencies-only]',
		7, -1, ['dependencies-only'], [])!
	arch := portlib.architecture(a.pos[0])!
	roots := a.pos[6..]
	mut selected := portlib.runtime_packages(a.pos[2], a.pos[3], roots)!
	if a.has('dependencies-only') {
		for name in roots { selected.delete(name) }
	}
	ordered := portlib.named(portlib.tsv(os.join_path(a.pos[2], 'order.tsv'))!, 'package')!
	mut blocked := []string{}
	for name in portlib.keys(selected) {
		if selected[name]['status'] != 'verified' {
			blocked << '${name} (${selected[name]['status']})'
		}
	}
	portlib.require(blocked.len == 0, 'runtime closure has unverified archives: ${blocked.join(', ')}')!
	mut archives := []string{}
	for name in portlib.keys(selected) {
		row := selected[name]
		version := ordered[name]['version']
		path := portlib.resolve_from(a.pos[1], row['archive'])
		real := portlib.real(path)!
		portlib.require(row['version'] == version && os.file_name(real) in [
			'${name}-${version}-${arch}.pkg.tar.zst',
			'${name}-${version}-any.pkg.tar.zst',
		],
			'${name}: archive differs from the release plan')!
		portlib.require(portlib.sha(real)! == row['archive_sha256'], '${name}: archive bytes changed after verification')!
		archives << real
	}
	portlib.require(archives.len > 0, 'empty runtime closure')!
	portlib.run(['feed', 'publish', a.pos[4], a.pos[5], arch, ...archives])!
}

fn main() {
	publish() or {
		eprintln(err)
		exit(1)
	}
}
