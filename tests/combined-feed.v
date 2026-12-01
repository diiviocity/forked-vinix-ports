import os
import portlib
import strings

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'combined-feed.v ARCH KEYS AUDITOR WORK SOURCES... [--install NAME | --publish-only] [--cross-sdk]', 5, -1, [
		'publish-only',
		'cross-sdk',
	], ['install'])!
	arch := portlib.architecture(options.pos[0])!
	keys := os.real_path(options.pos[1])
	auditor := os.real_path(options.pos[2])
	work := portlib.output_path(options.pos[3])
	portlib.require(!options.has('publish-only') || !options.has('install'), '--install and --publish-only are mutually exclusive')!
	os.mkdir(work)!
	selected := portlib.collect_packages(options.pos[4..].map(os.real_path(it)), arch)!
	names := portlib.keys(selected)
	mut table := strings.new_builder(4096)
	table.write_string(portlib.tsv_row(['name', 'version', 'sha256', 'archive']))
	for name in names {
		row := selected[name]
		table.write_string(portlib.tsv_row([name, row.version, row.digest, row.path]))
	}
	os.write_file(os.join_path(work, 'selection.tsv'), table.str())!
	repo := os.join_path(work, 'repo')
	client := os.join_path(work, 'client')
	portlib.logged(os.join_path(work, 'publish.log'), ['feed', 'publish', keys, repo, arch,
		...names.map(selected[it].path)])!
	if options.has('publish-only') { return }
	mut install := ['feed', 'install', keys, repo, arch, client, '--fakeroot']
	if options.has('cross-sdk') { install << '--cross-sdk' }
	install << if options.has('install') { options.options['install'] } else { names }
	portlib.logged(os.join_path(work, 'install.log'), install)!
	portlib.logged(os.join_path(work, 'audit.log'), [auditor, arch, client])!
	print(os.read_file(os.join_path(work, 'audit.log'))!)
}
