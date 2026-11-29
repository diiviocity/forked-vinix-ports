// Emit one edited serial line to ash. Vinix COM reads wait for exactly the
// requested byte count. The port does not supply a terminal line discipline.
module main

#include <unistd.h>

fn C.read(int, voidptr, uint) int
fn C.write(int, voidptr, uint) int

fn main() {
	mut line := []u8{}
	mut byte := u8(0)
	for {
		if C.read(0, &byte, 1) != 1 {
			exit(1)
		}
		match byte {
			3 {
				eprintln('^C')
				return
			}
			4 {
				if line.len == 0 {
					exit(1)
				}
				break
			}
			8, 127 {
				if line.len > 0 {
					line.delete_last()
					eprint('\b \b')
				}
			}
			10, 13 { break }
			else {
				line << byte
				C.write(2, &byte, 1)
			}
		}
	}
	eprint('\r\n')
	println(line.bytestr())
}
