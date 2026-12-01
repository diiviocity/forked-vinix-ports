import os
import portlib

fn main() {
	code := run() or {
		eprintln(err)
		exit(1)
	}
	exit(code)
}

fn run() !int {
	options := portlib.args(os.args[1..], 'archive-pages.v ARCH ARCHIVE... [--inventory]', 2, -1, ['inventory'], [])!
	return portlib.archive_pages(portlib.architecture(options.pos[0])!, options.pos[1..], options.has('inventory'))
}
