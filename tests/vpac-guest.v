import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'vpac-guest.v ARCH REPO KEYS FINGERPRINT UPDATE_RECEIPT AUDITOR BOOT ISO WORK [--scenario all|install|upgrade] [--package-command vpac|pkg] [--upgrade-https] [--signed-update DIR] [--staged-root DIR]', 9, 9, ['upgrade-https'], [
		'scenario',
		'package-command',
		'signed-update',
		'staged-root',
	])!
	arch := portlib.architecture(options.pos[0])!
	paths := options.pos[1..].map(portlib.output_path(it))
	repo, keys, pin_path, receipt, auditor, boot, iso, work := paths[0], paths[1], paths[2], paths[3], paths[4], paths[5], paths[6], paths[7]
	scenario := if options.has('scenario') { options.value('scenario') } else { 'all' }
	cmd := if options.has('package-command') { options.value('package-command') } else { 'vpac' }
	https := options.has('upgrade-https')
	portlib.require(scenario in ['all', 'install', 'upgrade'] && cmd in ['vpac', 'pkg'], 'invalid scenario or package command')!
	portlib.require(!https || scenario != 'install', '--upgrade-https requires an upgrade scenario')!
	staged := if options.has('staged-root') {
		portlib.real(options.value('staged-root'))!
	} else {
		''
	}
	portlib.require(staged == '' || !portlib.within(work, staged), 'put test output outside the staged root')!
	os.mkdir(work)!
	pin := os.read_file(pin_path)!.trim_space()
	trust := os.join_path(work, 'client-keys')
	client := os.join_path(work, 'client')
	image := os.join_path(work, 'image')
	root := os.join_path(image, 'root')
	portlib.logged(os.join_path(work, 'trust.log'), ['feed', 'trust', trust,
		os.join_path(repo, 'test-signer.asc'), pin])!
	repository := 'var/lib/vinix/repository/${arch}'
	if staged != '' {
		seed := os.join_path(staged, repository)
		for file in ['vinix.db', 'vinix.db.sig'] {
			portlib.require(portlib.sha(os.join_path(seed, file))! == portlib.sha(os.join_path(repo, arch, file))!,
				'staged root has a different seed ${file}')!
		}
		portlib.logged(os.join_path(work, 'staged-input.log'), ['sha256sum',
			os.join_path(seed, 'vinix.db'), os.join_path(seed, 'vinix.db.sig')])!
		os.mkdir(image)!
		portlib.run(['cp', '-al', staged, root])!
	} else {
		package := if cmd == 'pkg' { 'vinix-pkg' } else { 'vpac' }
		portlib.logged(os.join_path(work, 'install.log'), ['feed', 'install', trust, repo, arch,
			client, '--fakeroot', package, 'busybox-init', 'vinix-keyring', 'vinix-accounts',
			'vinix-filesystem'])!
		portlib.logged(os.join_path(work, 'stage.log'), [
			...portlib.tool('tools/stage-image.v'),
			arch,
			client,
			repo,
			image,
			auditor,
			pin,
		])!
	}
	initial := os.join_path(root, repository)
	old := 'ca-certificates-bundle-20261020-2-any.pkg.tar.zst'
	entries := os.ls(initial)!
	portlib.require(os.is_file(os.join_path(initial, old)) && entries.any(it.starts_with('netbase-') && it.ends_with('.pkg.tar.zst')),
		'initial feed needs CA bundle release 2 and netbase')!
	new, digest := portlib.receipt_archive(receipt)!
	filename := os.base(new)
	portlib.require(filename == 'ca-certificates-bundle-20261020-3-any.pkg.tar.zst', 'expected CA bundle release 3 in the update receipt')!
	portlib.require(portlib.sha(new)! == digest, 'update archive differs from its build receipt')!
	update := if options.has('signed-update') {
		os.real_path(options.value('signed-update'))
	} else {
		os.join_path(work, 'update')
	}
	if options.has('signed-update') {
		portlib.require(portlib.sha(os.join_path(update, arch, filename))! == digest, 'reused signed update differs from its build receipt')!
	} else {
		mut siblings := entries.filter(it != old && it.ends_with('.pkg.tar.zst'))
		siblings.sort()
		portlib.logged(os.join_path(work, 'publish-update.log'), ['feed', 'publish', keys, update,
			arch, new, ...siblings.map(os.join_path(initial, it))])!
	}
	delta := os.join_path(root, 'var/lib/vinix/test-update')
	os.mkdir(delta, mode: 0o755)!
	for base in ['vinix.db', 'vinix.files', filename] {
		for name in [base, base + '.sig'] {
			file := os.join_path(delta, name)
			os.cp(os.join_path(update, arch, name), file)!
			os.chmod(file, 0o644)!
		}
	}
	fixture := os.join_path(work, 'fixture.sh')
	settings := 'VPAC_TEST_SCENARIO=${scenario}\nVPAC_TEST_PACKAGE_COMMAND=${cmd}\nVPAC_TEST_UPGRADE_HTTPS=${int(https)}\n'
	os.write_file(fixture, settings + os.read_file(os.join_path(portlib.root, 'tests/userland/vpac.sh'))!)!
	disk := os.join_path(work, 'disk')
	mut launch := []string{}
	if 'VINIX_QEMU_TIMEOUT' !in os.environ() { launch << ['env', 'VINIX_QEMU_TIMEOUT=720'] }
	launch << [...portlib.tool('tests/disk-root.v'), arch, root, fixture, iso, boot, disk,
		'--link-inputs']
	portlib.logged(os.join_path(work, 'boot.log'), launch)!
	mut files := os.ls(work)!.filter(it.ends_with('.log'))
	files.sort()
	files << ['fixture.sh', 'disk/guest/serial.log', 'disk/receipts.sha256']
	portlib.write_new(os.join_path(work, 'receipts.sha256'), portlib.receipt(files, work)!)!
}
