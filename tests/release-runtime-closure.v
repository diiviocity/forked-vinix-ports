// Verify that both installed clients and the seed match source archive coverage.
module main

import os
import portlib
import strings

fn check_client(path string, expected map[string]map[string]string) ! {
	files := os.glob(os.join_path(path, 'db', 'local', '*', 'desc'))!
	mut descriptions := []map[string]string{}
	for file in files { descriptions << portlib.desc(os.read_file(file)!) }
	actual := portlib.named(descriptions, 'NAME')!
	missing := portlib.keys(expected).filter(it !in actual)
	extra := portlib.keys(actual).filter(it !in expected)
	changed := portlib.keys(expected).filter(it in actual && expected[it]['version'] != actual[it]['VERSION'])
	portlib.require(missing.len + extra.len + changed.len == 0,
		'${path}: missing ${missing}, extra ${extra}, changed versions ${changed}')!
}

fn check() ! {
	a := portlib.args(os.args[1..], 'release-runtime-closure PLAN COVERAGE FEED DESKTOP GRAPHICS OUTPUT', 6, 6, [], [])!
	plan, coverage, feed_path := a.pos[0], a.pos[1], a.pos[2]
	packages := portlib.named(portlib.tsv(coverage)!, 'package')!
	planned := portlib.named(portlib.tsv(os.join_path(plan, 'order.tsv'))!, 'package')!
	portlib.require(packages.len > 0 && portlib.keys(packages) == portlib.keys(planned),
		'archive coverage does not match the source plan')!
	for name, row in packages {
		portlib.require(row['status'] == 'verified' && row['version'] == planned[name]['version'],
			'source plan has no verified archive for ${name} ${planned[name]['version']}')!
	}
	desktop := portlib.runtime_packages(plan, coverage, ['vinix-release-desktop'])!
	graphics := portlib.runtime_packages(plan, coverage, ['vinix-release-desktop', 'vinix-release-x11'])!
	feed := portlib.named(portlib.tsv(feed_path)!, 'name')!
	missing := portlib.keys(graphics).filter(it !in feed)
	portlib.require(missing.len == 0, 'signed seed omits runtime packages: ${missing}')!
	for name, row in feed {
		source := packages[name]
		portlib.require(name in packages && row['version'] == source['version']
			&& row['archive'] == os.file_name(source['archive']) && row['sha256'] == source['archive_sha256'],
			'signed seed archive differs from verified coverage: ${name}')!
	}
	check_client(a.pos[3], desktop)!
	check_client(a.pos[4], graphics)!
	mut out := strings.new_builder(4096)
	out.write_string('package\tversion\tdesktop\tdesktop_x11\tsigned_seed\tarchive_sha256\n')
	for name in portlib.keys(packages) {
		row := packages[name]
		out.write_string(portlib.tsv_row([name, row['version'], int(name in desktop).str(),
			int(name in graphics).str(), int(name in feed).str(), row['archive_sha256']]))
	}
	portlib.write_new(a.pos[5], out.str())!
	println('${packages.len} verified outputs, ${feed.len} signed seed packages, ${desktop.len} desktop packages, ${graphics.len} desktop and X11 packages')
}

fn main() {
	check() or {
		eprintln(err)
		exit(1)
	}
}
