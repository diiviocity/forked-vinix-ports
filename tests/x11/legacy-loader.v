// Check the installed legacy GLX and DRI libraries before testing a server.
module main

import dl

type DriverExtensions = fn () voidptr

fn verify() ! {
	client := dl.open_opt('/usr/lib/libGL.so.1', dl.rtld_now | dl.rtld_local)!
	defer { dl.close(client) }
	dl.sym_opt(client, 'glXQueryVersion')!
	driver := dl.open_opt('/usr/lib/xorg/modules/dri/swrast_dri.so', dl.rtld_now | dl.rtld_local)!
	defer { dl.close(driver) }
	entry := dl.sym_opt(driver, '__driDriverGetExtensions_swrast')!
	extensions := unsafe { DriverExtensions(usize(entry)) }
	if isnil(extensions()) {
		return error('the installed swrast driver returned no DRI extensions')
	}
	println('Legacy GLX client and swrast DRI driver loaded from the signed root')
}

fn main() {
	verify() or {
		eprintln(err)
		exit(1)
	}
}
