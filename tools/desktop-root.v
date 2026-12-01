import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'desktop-root.v ARCH REPO AUDITOR WORK FINGERPRINT [--install-only | --native-layer DIR]', 5, 5, ['install-only'], ['native-layer'])!
	arch := portlib.architecture(options.pos[0])!
	repo := os.real_path(options.pos[1])
	auditor := os.real_path(options.pos[2])
	work := portlib.output_path(options.pos[3])
	pin := options.pos[4]
	portlib.require(!options.has('install-only') || !options.has('native-layer'), '--native-layer requires image staging')!
	os.mkdir(work)!
	trust := os.join_path(work, 'trust')
	client := os.join_path(work, 'client')
	portlib.logged(os.join_path(work, 'trust.log'), ['feed', 'trust', trust,
		os.join_path(repo, 'test-signer.asc'), pin])!
	portlib.logged(os.join_path(work, 'install.log'), ['feed', 'install', trust, repo, arch, client,
		'--fakeroot', 'vinix-release-desktop'])!
	portlib.logged(os.join_path(work, 'audit.log'), [auditor, arch, client])!
	db := os.join_path(client, 'db/local')
	mut owned := map[string][]string{}
	for record in os.ls(db)! {
		desc := os.join_path(db, record, 'desc')
		if !os.is_file(desc) { continue }
		name := portlib.desc(os.read_file(desc)!)['NAME']
		portlib.require(name != '', 'missing package name in ${desc}')!
		owned[name] = os.read_lines(os.join_path(db, record, 'files'))!
	}
	owners := {
		'busybox':            'bin/sh'
		'vinix-desktop-init': 'sbin/init'
		'vpac':               'usr/bin/vpac'
		'vinix-pkg':          'usr/bin/pkg'
		'vinix-keyring':      'usr/share/vpac/keyrings/vinix.gpg'
		'gcc':                'usr/bin/gcc'
		'binutils':           'usr/bin/ld'
		'make':               'usr/bin/make'
		'zsh':                'bin/zsh'
		'btop':               'usr/bin/btop'
	}
	for name, path in owners {
		portlib.require(path in owned[name], 'expected ${name} to own /${path}')!
	}
	if arch == 'aarch64' {
		portlib.require('usr/libexec/vinix-desktop-watchdog' in owned['vinix-desktop-init'], 'expected vinix-desktop-init to own /usr/libexec/vinix-desktop-watchdog')!
	}
	for relative in ['etc/alpine-release', 'etc/apk', 'lib/apk/db', 'sbin/apk', 'usr/sbin/apk',
		'usr/bin/apk'] {
		path := os.join_path(client, 'root', relative)
		portlib.require(!os.exists(path) && !os.is_link(path), 'unexpected Alpine package-management path /${relative}')!
	}
	if !options.has('install-only') {
		mut command := [...portlib.tool('tools/stage-image.v'), arch, client, repo,
			os.join_path(work, 'image'), auditor, pin]
		if options.has('native-layer') {
			command << ['--native-layer', os.real_path(options.value('native-layer'))]
		}
		portlib.logged(os.join_path(work, 'stage.log'), command)!
	}
	mut logs := os.ls(work)!.filter(it.ends_with('.log'))
	logs.sort()
	portlib.write_new(os.join_path(work, 'receipts.sha256'), portlib.receipt(logs, work)!)!
}
