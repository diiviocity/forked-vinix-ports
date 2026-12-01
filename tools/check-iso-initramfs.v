import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'check-iso-initramfs.v PREPARED ISO [--stream]', 2, 2, ['stream'], [])!
	checksum := portlib.verify_iso(options.pos[0], options.pos[1], options.has('stream')) or {
		return error('${options.pos[1]}: ${err}')
	}
	println('${checksum}  prepared initramfs verified in ${options.pos[1]}')
}
