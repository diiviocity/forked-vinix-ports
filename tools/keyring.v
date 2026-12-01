import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'keyring.v prepare PUBLIC_KEY FINGERPRINT VERSION OUTPUT | keyring.v seed ROOT FINGERPRINT', 3, 5, [], [])!
	pin := portlib.fingerprint(options.pos[2])!
	match options.pos[0] {
		'prepare' {
			portlib.require(options.pos.len == 5, 'prepare requires PUBLIC_KEY FINGERPRINT VERSION OUTPUT')!
			portlib.prepare_keyring(options.pos[1], pin, options.pos[3], options.pos[4])!
		}
		'seed' {
			portlib.require(options.pos.len == 3, 'seed requires ROOT FINGERPRINT')!
			portlib.seed_keyring(options.pos[1], pin)!
		}
		else { return error('expected prepare or seed') }
	}
}
