import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'accounts-upgrade.v OLD NEW KEYS WORK ARCH', 5, 5, [], [])!
	old, new, keys, work := os.real_path(options.pos[0]), os.real_path(options.pos[1]), os.real_path(options.pos[2]), os.real_path(options.pos[3])
	arch := portlib.architecture(options.pos[4])!
	os.mkdir(work)!
	old_feed := os.join_path(work, 'old-feed')
	new_feed := os.join_path(work, 'new-feed')
	client := os.join_path(work, 'client')
	portlib.run(['feed', 'publish', keys, old_feed, arch, old])!
	portlib.run(['feed', 'publish', keys, new_feed, arch, new])!
	portlib.run(['feed', 'install', keys, old_feed, arch, client, '--fakeroot', 'vinix-accounts'])!
	etc := os.join_path(client, 'root/etc')
	mut edited := map[string]string{}
	for name, entry in {
		'passwd': 'fixture:x:45000:45000:Test:/nonexistent:/bin/false'
		'group':  'fixture:x:45000:'
		'shadow': 'fixture:!:0:0:99999:7:::'
	} {
		path := os.join_path(etc, name)
		value := os.read_file(path)! + entry + '\n'
		os.write_file(path, value)!
		edited[name] = value
	}
	config := os.read_file(os.join_path(client, 'config.vile'))!
	portlib.require(config.count('/old-feed/') == 1, 'expected exactly one initial feed in client configuration')!
	upgrade := os.join_path(client, 'upgrade.vile')
	os.write_file(upgrade, config.replace('/old-feed/', '/new-feed/'))!
	portlib.run(['fakeroot', '--', 'vpac', '--config', upgrade, 'u', '--sync', '--noconfirm'])!
	for name, value in edited {
		portlib.require(os.read_file(os.join_path(etc, name))! == value, 'local ${name} entries changed on upgrade')!
	}
	portlib.require(portlib.mode(os.join_path(etc, 'shadow'))! == 0o600, 'installed shadow permissions changed')!
	for name, entry in {
		'passwd': 'nobody:x:65534:65534:Unprivileged user:/nonexistent:/bin/false'
		'group':  'nobody:x:65534:'
		'shadow': 'nobody:*:0:0:99999:7:::'
	} {
		path := os.join_path(etc, name + '.pacnew')
		portlib.require(entry in os.read_lines(path)!, 'new ${name} default was not preserved for review')!
	}
	portlib.require(portlib.mode(os.join_path(etc, 'shadow.pacnew'))! == 0o600, 'new shadow defaults are not private')!
	db := os.join_path(client, 'db/local')
	portlib.require(os.is_dir(os.join_path(db, 'vinix-accounts-0.1.0-2'))
		&& !os.exists(os.join_path(db, 'vinix-accounts-0.1.0-1')), 'account seed version did not upgrade')!
	println('Account seed upgrade preserved local passwd, group and private shadow with the new defaults.')
}
