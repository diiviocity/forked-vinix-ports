// Exercise the installed client libraries without requiring a display server.
module main

import os

#include <X11/Xauth.h>
#include <X11/Xdmcp.h>
#include <xcb/xcb.h>
#flag -lXau
#flag -lXdmcp
#flag -lxcb

@[typedef]
struct C.XdmcpBuffer {
	data    &u8
	size    int
	pointer int
	count   int
}

fn C.XauFileName() &char
fn C.XdmcpReadCARD16(&C.XdmcpBuffer, &u16) int
fn C.xcb_parse_display(&char, &&char, &int, &int) int

fn main() {
	os.setenv('XAUTHORITY', '/tmp/display-fixture.Xauthority', true)
	assert unsafe { cstring_to_vstring(C.XauFileName()) } == '/tmp/display-fixture.Xauthority'

	packet := [u8(0x12), 0x34]!
	mut buffer := C.XdmcpBuffer{
		data:  unsafe { &packet[0] }
		size:  packet.len
		count: packet.len
	}
	mut value := u16(0)
	assert C.XdmcpReadCARD16(&buffer, &value) == 1
	assert value == 0x1234 && buffer.pointer == 2

	mut host := &char(unsafe { nil })
	mut display, mut screen := 0, 0
	assert C.xcb_parse_display(c'localhost:42.1', &host, &display, &screen) == 1
	assert unsafe { cstring_to_vstring(host) } == 'localhost'
	unsafe { C.free(host) }
	assert display == 42 && screen == 1
	println('Xau, Xdmcp and XCB display checks passed.')
}
