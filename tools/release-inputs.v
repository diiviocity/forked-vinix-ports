import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'release-inputs.v ARCH REPO DESKTOP GRAPHICS NATIVE AUDITOR OUTPUT FINGERPRINT COMMIT RELEASE [--archive-coverage TSV] [--prepared-x11 DIR]', 10, 10, [], [
		'archive-coverage',
		'prepared-x11',
	])!
	inputs := portlib.ReleaseInputs{
		arch:     portlib.architecture(options.pos[0])!
		repo:     os.real_path(options.pos[1])
		desktop:  os.real_path(options.pos[2])
		graphics: os.real_path(options.pos[3])
		native:   os.real_path(options.pos[4])
		auditor:  os.real_path(options.pos[5])
		output:   portlib.output_path(options.pos[6])
		pin:      options.pos[7]
		commit:   options.pos[8]
		release:  options.pos[9]
		coverage: options.value('archive-coverage')
		prepared: options.value('prepared-x11')
	}
	inputs.assemble()!
}
