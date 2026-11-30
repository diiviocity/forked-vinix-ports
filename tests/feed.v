// Build an isolated file repository and install its signed packages in a new SDK.
module main

import encoding.base64
import x.json2
import net.urllib
import os

fn output(argv []string) !string {
	result := os.exec(argv)
	if result.exit_code != 0 {
		return error('${argv[0]} exited ${result.exit_code}: ${result.output}')
	}
	return result.output
}

fn gpg(keyring string, args []string) !string {
	mut cmd := ['gpg', '--homedir', keyring, '--batch', '--no-tty']
	cmd << args
	return output(cmd)
}

fn trust_key(state string, key string, fingerprint string) ! {
	trust := os.join_path(state, 'verify')
	os.mkdir(trust, mode: 0o700)!
	// GnuPG uses Unix sockets even for public imports. Deep SDK paths can
	// exceed the socket name limit. Transfer only its public databases.
	home := output(['mktemp', '-d', '/tmp/vinix-feed.XXXXXXXX'])!.trim_space()
	defer { os.rmdir_all(home) or {} }
	gpg(home, ['--no-autostart', '--import', key])!
	records := gpg(home, ['--no-autostart', '--with-colons', '--fingerprint', '--list-keys'])!.split_into_lines()
	fingerprints := records.filter(it.starts_with('fpr:'))
	if records.filter(it.starts_with('pub:')).len != 1 || fingerprints.len == 0
		|| fingerprints[0].split(':')[9] != fingerprint {
		return error('public key does not match the expected test signer fingerprint')
	}
	ownertrust := os.join_path(trust, 'fixture-ownertrust')
	os.write_file(ownertrust, fingerprint + ':6:\n')!
	gpg(home, ['--no-autostart', '--import-ownertrust', ownertrust])!
	gpg(home, ['--no-autostart', '--check-trustdb'])!
	keybox := if os.is_file(os.join_path(home, 'pubring.kbx')) { 'pubring.kbx' } else { 'pubring.gpg' }
	for filename in [keybox, 'trustdb.gpg'] {
		os.cp(os.join_path(home, filename), os.join_path(trust, filename))!
	}
}

// Keep private signing material out of every repository and consumer root.
fn keys(state string) ! {
	os.mkdir(state, mode: 0o700)!
	signer := os.join_path(state, 'signing')
	os.mkdir(signer, mode: 0o700)!
	gpg(signer, ['--pinentry-mode', 'loopback', '--passphrase', '', '--quick-generate-key',
		'Vinix ports test signer <ports-test@example.invalid>', 'ed25519', 'sign', '0'])!
	records := gpg(signer, ['--with-colons', '--fingerprint', '--list-keys'])!.split_into_lines()
	fingerprints := records.filter(it.starts_with('fpr:'))
	if fingerprints.len != 1 {
		return error('expected one signing fingerprint in the new keyring')
	}
	fingerprint := fingerprints[0].split(':')[9]
	os.write_file(os.join_path(state, 'signer.fingerprint'), fingerprint + '\n')!
	public_key := os.join_path(state, 'signer.asc')
	gpg(signer, ['--output', public_key, '--armor', '--export', fingerprint])!
	trust_key(state, public_key, fingerprint)!
}

fn metadata_value(raw string, key string) !string {
	prefix := key + ' = '
	values := raw.split_into_lines().filter(it.starts_with(prefix))
	if values.len != 1 {
		return error('expected one ${key} in .PKGINFO')
	}
	return values[0][prefix.len..]
}

fn publish(state string, repo string, arch string, archives []string) ! {
	fingerprint := os.read_file(os.join_path(state, 'signer.fingerprint'))!.trim_space()
	signer := os.join_path(state, 'signing')
	trust := os.join_path(state, 'verify')
	os.mkdir(repo)!
	stage := os.join_path(repo, '.staging')
	os.mkdir(stage)!
	mut names := map[string]bool{}
	mut staged := []string{}
	mut receipts := ['name\tversion\tarch\tarchive\tsha256']
	mut signatures := map[string]string{}
	for archive in archives {
		name := os.file_name(archive)
		target := os.join_path(stage, name)
		if !name.ends_with('.pkg.tar.zst') || os.exists(target) {
			return error('expected a distinct .pkg.tar.zst archive, got ${archive}')
		}
		os.cp(archive, target)!
		raw := output(['bsdtar', '-xOf', target, '.PKGINFO'])!
		id := metadata_value(raw, 'pkgname')!
		pkg_arch := metadata_value(raw, 'arch')!
		if id in names || pkg_arch !in [arch, 'any'] {
			return error('duplicate package name or incompatible architecture: ${name}')
		}
		names[id] = true
		digest := output(['sha256sum', target])!.all_before(' ')
		version := metadata_value(raw, 'pkgver')!
		receipts << [id, version, pkg_arch, name, digest].join('\t')
		gpg(signer, ['--pinentry-mode', 'loopback', '--passphrase', '', '--local-user', fingerprint,
			'--output', target + '.sig', '--detach-sign', target])!
		gpg(trust, ['--verify', target + '.sig', target])!
		signatures['${id}-${version}/desc'] = base64.encode(os.read_bytes(target + '.sig')!)
		staged << target
	}
	mut repo_add := ['env', 'GNUPGHOME=' + signer, 'repo-add', '--nocolor', '--sign']
	// Pacman 6 embeds signatures by default. Pacman 7 accepts an explicit flag.
	if output(['repo-add', '--help'])!.contains('--include-sigs') {
		repo_add << '--include-sigs'
	}
	db := os.join_path(stage, 'vinix.db.tar.gz')
	repo_add << ['--key', fingerprint, db]
	repo_add << staged
	print(output(repo_add)!)
	for member, signature in signatures {
		if !output(['bsdtar', '-xOf', db, member])!.contains('\n%PGPSIG%\n' + signature + '\n') {
			return error('signed database is missing the package signature in ${member}')
		}
	}
	for index in ['vinix.db', 'vinix.files'] {
		path := os.join_path(stage, index)
		gpg(trust, ['--verify', path + '.sig', path])!
	}
	os.cp(os.join_path(state, 'signer.asc'), os.join_path(repo, 'test-signer.asc'))!
	os.cp(os.join_path(state, 'signer.fingerprint'), os.join_path(repo, 'test-signer.fingerprint'))!
	os.write_file(os.join_path(repo, 'packages.tsv'), receipts.join('\n') + '\n')!
	os.rename(stage, os.join_path(repo, arch))!
}

fn install(state string, repo string, arch string, client string, packages []string, fakeroot bool, cross_sdk bool) ! {
	if packages.any(it.len == 0 || it.starts_with('-') || it.contains('/')) {
		return error('expected package names from the signed repository')
	}
	if cross_sdk && arch == os.uname().machine {
		return error('--cross-sdk requires a foreign package architecture')
	}
	os.mkdir(client)!
	for subdir in ['root', 'db/local', 'db/sync', 'cache', 'hooks'] {
		os.mkdir_all(os.join_path(client, subdir))!
	}
	root := os.join_path(client, 'root')
	font_hook := '60-update-x11-misc-fonts.hook'
	mask := os.join_path(client, 'hooks', font_hook)
	if cross_sdk {
		// libalpm's chroot cannot run a foreign executable on this worker.
		// Run the packaged index generator under user-mode QEMU after installation.
		os.symlink('/dev/null', mask)!
	}
	defer {
		if cross_sdk {
			os.rm(mask) or {}
		}
	}
	os.write_file(os.join_path(client, 'db/local/ALPM_DB_VERSION'), '9\n')!
	config := os.join_path(client, 'config.vile')
	url := 'file://' + os.join_path(repo, arch).split('/').map(urllib.path_escape(it)).join('/')
	os.write_file(config, [
		'path-root = ' + json2.encode(os.join_path(client, 'root') + '/'),
		'path-db = ' + json2.encode(os.join_path(client, 'db') + '/'),
		'path-cache = [' + json2.encode(os.join_path(client, 'cache') + '/') + ']',
		'path-gpg = ' + json2.encode(os.join_path(state, 'verify') + '/'),
		'path-log = ' + json2.encode(os.join_path(client, 'vpac.log')),
		'path-hook = [' + json2.encode(os.join_path(client, 'hooks') + '/') + ']',
		'pkg-arch = ' + json2.encode(arch),
		'network-siglevel = ["package", "database"]',
		'network-user = ""',
		'network-disable-sandbox = true',
		'repositories = list(sync-repo("vinix", [' + json2.encode(url) + ']))',
	].join('\n') + '\n')!
	mut cmd := if fakeroot { ['fakeroot', '--'] } else { ['unshare', '-Urn'] }
	cmd << [os.find_abs_path_of_executable('vpac')!, '--config', config, 'i', '--noconfirm']
	cmd << packages
	os.setenv('LC_ALL', 'C', true)
	result := os.exec(cmd)
	os.write_file(os.join_path(client, 'install.log'), result.output)!
	print(result.output)
	if result.exit_code != 0 {
		return error('vpac install exited ${result.exit_code}')
	}
	if result.output.split_into_lines().any(it.starts_with('error:')) {
		return error('vpac reported a transaction error in the install log')
	}
	if cross_sdk && os.is_file(os.join_path(root, 'usr/share/libalpm/hooks', font_hook)) {
		program := os.join_path(root, 'usr/bin/mkfontscale')
		font_dir := os.join_path(root, 'usr/share/fonts/X11/misc')
		print(output(['env', 'VPAC_TARGET_ARCH=' + arch, 'VPAC_MAKEPKG_ROOT=' + root,
			'vinix-run', program, '-b', '-s', '-l', font_dir])!)
	}
}

fn command(args []string) ! {
	if args.len == 2 && args[0] == 'keys' {
		keys(os.abs_path(args[1]))!
		return
	}
	if args.len == 4 && args[0] == 'trust' {
		state := os.abs_path(args[1])
		os.mkdir(state, mode: 0o700)!
		trust_key(state, os.abs_path(args[2]), args[3])!
		return
	}
	if args.len >= 5 && args[3] in ['x86_64', 'aarch64'] {
		state, repo := os.abs_path(args[1]), os.abs_path(args[2])
		if args[0] == 'publish' {
			publish(state, repo, args[3], args[4..])!
			return
		}
		if args[0] == 'install' && args.len >= 6 {
			fakeroot := args[5] == '--fakeroot'
			mut first_package := if fakeroot { 6 } else { 5 }
			cross_sdk := first_package < args.len && args[first_package] == '--cross-sdk'
			if cross_sdk {
				first_package++
			}
			packages := args[first_package..]
			if packages.len == 0 {
				return error('expected at least one package name')
			}
			install(state, repo, args[3], os.abs_path(args[4]), packages, fakeroot, cross_sdk)!
			return
		}
	}
	eprintln('usage: feed keys NEW_KEY_STATE')
	eprintln('       feed trust NEW_CLIENT_KEY_STATE PUBLIC_KEY EXPECTED_FINGERPRINT')
	eprintln('       feed publish KEY_STATE NEW_REPO ARCH PACKAGE_ARCHIVE...')
	eprintln('       feed install KEY_STATE REPO ARCH NEW_CLIENT [--fakeroot] [--cross-sdk] PACKAGE_NAME...')
	exit(2)
}

fn main() {
	command(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
