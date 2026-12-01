import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'bundle-x11.v ARCH DESKTOP X11 AUDITOR OUTPUT [--prepared DIR]', 5, 5, [], ['prepared'])!
	portlib.bundle_x11(portlib.architecture(options.pos[0])!, options.pos[1], options.pos[2],
		options.pos[3], options.pos[4], options.value('prepared'))!
}
