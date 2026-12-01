// SPDX-License-Identifier: GPL-2.0-or-later
module main

import os
import vinixsokol

const runtime = '/usr/libexec/vinix-vendetta'

fn prepare(source string, vinix string, ui2 string, modules string) ! {
	os.mkdir_all(modules)!
	os.symlink(ui2, os.join_path(modules, 'ui2'))!
	support := os.join_path(vinix, 'build-support', 'vendetta', 'backend')
	install_vinix_backend(@VEXEROOT, modules, source, support)!

	backend := os.join_path(source, 'src', 'vinix_player.v')
	bundle_root := r'${vinix_player_root}'
	vinixsokol.replace_in(backend, '${bundle_root}/usr/lib/dri', '/usr/lib/mesa24/dri')!
	for line in [
		"\tos.setenv('ALSA_CONFIG_DIR', '${bundle_root}/usr/share/alsa', false)\n",
		"\tos.setenv('SPA_PLUGIN_DIR', '${bundle_root}/usr/lib/spa-0.2', false)\n",
		"\tos.setenv('PIPEWIRE_MODULE_DIR', '${bundle_root}/usr/lib/pipewire-0.3', false)\n",
	] {
		vinixsokol.replace_in(backend, line, '')!
	}

	// Call the C function pointer through a typed V local.
	sapp := os.join_path(modules, 'sokol', 'sapp', 'vinix_sapp.c.v')
	vinixsokol.replace_in(sapp, 'seconds := C._sapp_vinix_deadline()',
		'deadline := C._sapp_vinix_deadline\n\t\t\t\tseconds := deadline()')!

	// The pinned ui2 revision commits a valid hex field on Enter.
	theme := os.join_path(source, 'src', 'theme.v')
	vinixsokol.replace_in(theme, '.hex_change {', '.hex_change, .hex_submit {\n\t\t\t\tif ev.kind == .hex_submit { st.open = ev.open }')!
}

fn install(source string, package_dir string) ! {
	app := package_dir + runtime
	os.mkdir_all(app)!
	os.cp_all(os.join_path(source, 'assets'), os.join_path(app, 'assets'), true)!
	os.write_file(os.join_path(app, 'fonts.conf'), '<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <dir>${runtime}/assets/fonts</dir>
  <dir>/usr/share/fonts</dir>
  <cachedir prefix="xdg">fontconfig</cachedir>
</fontconfig>
')!
}

fn run(args []string) ! {
	if args.len == 5 && args[0] == 'prepare' {
		prepare(args[1], args[2], args[3], args[4])!
	} else if args.len == 3 && args[0] == 'install' {
		install(args[1], args[2])!
	} else {
		return error('usage: vendetta-build prepare SOURCE VINIX UI2 MODULES | install SOURCE PKGDIR')
	}
}

fn main() {
	run(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
