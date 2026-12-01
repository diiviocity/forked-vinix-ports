module portlib

import os
import crypto.sha256

pub fn fingerprint(value string) !string {
	pin := value.to_upper()
	require(pin.len in [40, 64] && pin.bytes().all((it >= 48 && it <= 57) || (it >= 65 && it <= 70)), 'expected the full OpenPGP fingerprint')!
	return pin
}

fn gpg(home string, arguments []string) !string {
	return command(['gpg', '--homedir', home, '--no-options', '--batch', '--no-tty', '--no-autostart',
		...arguments])
}

pub fn import_certificate(home string, public_key string, pin string) ! {
	records := gpg(home, ['--with-colons', '--import-options', 'show-only', '--import', public_key])!.split_into_lines()
	kinds := records.map(it.all_before(':'))
	require(kinds.filter(it == 'pub').len == 1 && 'sec' !in kinds && 'ssb' !in kinds, 'expected one public OpenPGP certificate')!
	first := records.filter(it.starts_with('fpr:'))
	require(first.len > 0 && first[0].split(':')#[9] or { '' } == pin, 'certificate fingerprint differs from the trusted release fingerprint')!
	gpg(home, ['--import', public_key])!
	secrets := gpg(home, ['--with-colons', '--list-secret-keys'])!
	require(!secrets.split_into_lines().any(it.starts_with('sec:') || it.starts_with('ssb:')), 'secret key found in verification keyring')!
}

pub fn prepare_keyring(public_key string, pin string, version string, output string) ! {
	require(version.split('.').all(it.len > 0 && it.bytes().all(it >= 48 && it <= 57)), 'expected a numeric keyring package version')!
	home := tmp('vinix-key')!
	defer { os.rmdir_all(home) or {} }
	import_certificate(home, public_key, pin)!
	exported := os.join_path(home, 'exported.gpg')
	gpg(home, ['--output', exported, '--export', pin])!
	require(os.file_size(exported) > 0, 'could not export public certificate')!
	pin_text := pin + '\n'
	recipe := os.read_file(os.join_path(root, 'ports/vinix-keyring/PKGBUILD.vile.in'))!
	os.mkdir(output)!
	os.cp(exported, os.join_path(output, 'vinix.gpg'))!
	os.write_file(os.join_path(output, 'vinix.fingerprint'), pin_text)!
	os.write_file(os.join_path(output, 'PKGBUILD.vile'), recipe.replace('@VERSION@', version)
		.replace('@PUBLIC_SHA256@', sha(exported)!).replace('@FINGERPRINT_SHA256@', sha256.hexhash(pin_text)))!
}

pub fn reject_symlink(root_dir string, relative string) ! {
	mut path := root_dir
	for part in relative.split('/') {
		path = os.join_path(path, part)
		require(!os.is_link(path), 'unexpected symlink in image path: ${path}')!
	}
}

pub fn seed_keyring(path string, pin string) ! {
	image := real(path)!
	require(image != '/' && os.is_dir(image), 'expected a staged image directory')!
	certificates := os.join_path(image, 'usr/share/vpac/keyrings')
	parent := os.join_path(image, 'etc/vpac.d')
	for relative in ['etc/vpac.d', 'usr/share/vpac/keyrings/vinix.gpg',
		'usr/share/vpac/keyrings/vinix.fingerprint'] {
		reject_symlink(image, relative)!
	}
	require(os.read_file(os.join_path(certificates, 'vinix.fingerprint'))!.trim_space() == pin, 'installed keyring fingerprint differs from the trusted release fingerprint')!
	os.mkdir_all(parent)!
	dest := os.join_path(parent, 'gnupg')
	if os.exists(dest) || os.is_link(dest) {
		require(!os.is_link(dest) && os.is_dir(dest) && os.ls(dest)!.len == 0, 'verification keyring already exists: ${dest}')!
	}
	home := tmp('vinix-key')!
	defer { os.rmdir_all(home) or {} }
	staging := temp_at(parent, '.gnupg')!
	defer { os.rmdir_all(staging) or {} }
	import_certificate(home, os.join_path(certificates, 'vinix.gpg'), pin)!
	trust := os.join_path(home, 'ownertrust')
	os.write_file(trust, '${pin}:6:\n')!
	gpg(home, ['--import-ownertrust', trust])!
	gpg(home, ['--check-trustdb'])!
	keybox := if os.is_file(os.join_path(home, 'pubring.kbx')) {
		'pubring.kbx'
	} else {
		'pubring.gpg'
	}
	for name in [keybox, 'trustdb.gpg'] {
		target := os.join_path(staging, name)
		os.cp(os.join_path(home, name), target)!
		os.chmod(target, 0o600)!
	}
	os.rename(staging, dest)!
}

pub fn temp_at(parent string, prefix string) !string {
	return command(['mktemp', '-d', os.join_path(parent, prefix + '.XXXXXX')])!.trim_space()
}
