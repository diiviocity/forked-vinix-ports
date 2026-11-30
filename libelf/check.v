module main

import os

#include <libelf.h>
#include <gelf.h>

fn C.elf_version(u32) u32
fn C.elf_memory(&char, usize) voidptr
fn C.elf_kind(voidptr) int
fn C.gelf_getclass(voidptr) int
fn C.elf_getshdrnum(voidptr, &usize) int
fn C.elf_end(voidptr) int

fn main() {
	bytes := os.read_bytes(os.args[1]) or { panic(err) }
	assert C.elf_version(C.EV_CURRENT) == C.EV_CURRENT
	elf := C.elf_memory(unsafe { &char(bytes.data) }, usize(bytes.len))
	assert !isnil(elf)
	defer { C.elf_end(elf) }
	assert C.elf_kind(elf) == C.ELF_K_ELF
	assert C.gelf_getclass(elf) == C.ELFCLASS64
	mut sections := usize(0)
	assert C.elf_getshdrnum(elf, &sections) == 0 && sections > 0
	println('libelf read ${sections} section headers from ${os.args[1]}')
}
