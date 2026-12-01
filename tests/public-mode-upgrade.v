import json2
import net.urllib
import os
import portlib

const upgrades = ['binutils', 'freeglut', 'gcc', 'vinix-pkg', 'xf86-video-fbdev', 'xinit', 'xorg-server']

fn installed(client string) !map[string]string {
	dir := os.join_path(client, 'db/local')
	mut versions := map[string]string{}
	for entry in os.ls(dir)! {
		path := os.join_path(dir, entry, 'desc')
		if !os.is_file(path) { continue }
		fields := portlib.desc(os.read_file(path)!)
		name := fields['NAME']
		portlib.require(name != '' && name !in versions && fields['VALIDATION'] == 'pgp', '${path}: expected a unique signature-validated package')!
		versions[name] = fields['VERSION']
	}
	return versions
}

fn restricted(root string, relative string, mut result []string) ! {
	path := os.join_path(root, relative)
	mode := os.lstat(path)!.mode
	if mode & 0o170000 == 0o040000 {
		if mode & 0o001 == 0 { result << relative }
		for name in os.ls(path)! {
			restricted(root, relative + '/' + name, mut result)!
		}
	} else if mode & 0o170000 == 0o100000 && mode & 0o004 == 0 {
		result << relative
	}
}

fn inaccessible(root string) ![]string {
	mut result := []string{}
	for path in ['usr', 'etc/X11'] { restricted(root, path, mut result)! }
	result.sort()
	return result
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'public-mode-upgrade.v ARCH CLIENT FEED KEYRING AUDITOR SCRATCH OUTPUT', 7, 7, [], [])!
	arch := portlib.architecture(options.pos[0])!
	paths := options.pos[1..].map(portlib.output_path(it))
	original, feed, ring, auditor, scratch, out := paths[0], paths[1], paths[2], paths[3], paths[4], paths[5]
	initial := installed(original)!
	portlib.require(initial.len == 138, 'expected the original signed desktop-plus-X11 root')!
	planned := portlib.named(portlib.tsv(os.join_path(feed, 'packages.tsv'))!, 'name')!
	mut expected := map[string]string{}
	mut changed := []string{}
	for name in portlib.keys(initial) {
		portlib.require(name in planned, 'the updated feed omits installed packages')!
		expected[name] = planned[name]['version']
		if expected[name] != initial[name] { changed << name }
	}
	portlib.require(changed == upgrades, 'expected the permission-fixed packages and the vinix-pkg migration')!
	os.mkdir(out)!
	original_root := os.join_path(original, 'root')
	before := inaccessible(original_root)!
	portlib.require(before.len > 0, 'fixture does not contain the original restrictive modes')!
	os.write_file(os.join_path(out, 'before.txt'), before.join('\n') + '\n')!
	client := portlib.temp_at(scratch, 'vinix-mode-upgrade')!
	defer { os.rmdir_all(client) or {} }
	for name in ['root', 'db', 'hooks'] {
		portlib.run(['cp', '-a', os.join_path(original, name), os.join_path(client, name)])!
	}
	portlib.run(['cp', '-a', ring, os.join_path(client, 'keyring')])!
	os.mkdir(os.join_path(client, 'cache'))!
	config := os.join_path(client, 'config.vile')
	url := 'file://' + os.join_path(feed, arch).split('/').map(urllib.path_escape(it)).join('/')
	os.write_file(config, [
		'path-root = ${json2.encode(client + '/root/')}',
		'path-db = ${json2.encode(client + '/db/')}',
		'path-cache = [${json2.encode(client + '/cache/')}]',
		'path-gpg = ${json2.encode(client + '/keyring/')}',
		'path-log = ${json2.encode(client + '/vpac.log')}',
		'path-hook = [${json2.encode(client + '/hooks/')}]',
		'pkg-arch = ${json2.encode(arch)}',
		'network-siglevel = ["package", "database"]',
		'network-user = ""',
		'network-disable-sandbox = true',
		'repositories = list(sync-repo("vinix", [${json2.encode(url)}]))',
	].join('\n') + '\n')!
	transaction := os.join_path(out, 'transaction.log')
	result := portlib.run_log(transaction, ['fakeroot', '--', 'vpac', '--config', config, 'u',
		'--sync', '--noconfirm'])
	transaction_copy := os.join_path(client, 'vpac.log')
	if os.is_file(transaction_copy) { os.cp(transaction_copy, os.join_path(out, 'vpac.log'))! }
	portlib.require(result == 0 && !os.read_lines(transaction)!.any(it.starts_with('error:')), 'vpac reported an upgrade error in ${transaction}')!
	portlib.require(installed(client)! == expected, 'the installed versions do not match the signed upgrade')!
	portlib.logged(os.join_path(out, 'installed-root.log'), [auditor, arch, client])!
	after := inaccessible(os.join_path(client, 'root'))!
	os.write_file(os.join_path(out, 'after.txt'), after.map(it + '\n').join(''))!
	portlib.require(after.len == 0, '${after.len} public paths are still restricted after the upgrade')!
	portlib.require(installed(original)! == initial && inaccessible(original_root)! == before, 'the original client changed during the upgrade test')!
	println('${arch}: upgraded ${upgrades.len} signed packages and restored ${before.len} public paths')
}
