module portlib

import os

#include <stdio.h>
#include <sys/file.h>
#include <fcntl.h>

fn C.popen(&char, &char) &C.FILE
fn C.pclose(&C.FILE) int
fn C.flock(int, int) int

pub fn lock_exclusive(path string) !os.File {
	mut file := os.open_file(path, 'a+')!
	if C.fcntl(file.fd, C.F_SETFD, C.FD_CLOEXEC) != 0 || C.flock(file.fd, C.LOCK_EX) != 0 {
		file.close()
		return error('could not acquire queue lock: ${path}')
	}
	return file
}

pub struct Stream {
	file &C.FILE = unsafe { nil }
	pipe bool
}

pub fn stream_file(path string) !Stream {
	file := C.fopen(path.str, c'rb')
	require(!isnil(file), 'cannot open ${path}')!
	return Stream{file, false}
}

pub fn stream_command(argv []string) !Stream {
	shell := argv.map(os_quote(it)).join(' ')
	file := C.popen(shell.str, c'r')
	require(!isnil(file), 'cannot run ${argv[0]}')!
	return Stream{file, true}
}

pub fn (stream Stream) close() ! {
	if stream.pipe {
		require(C.pclose(stream.file) == 0, 'archive stream command failed')!
	} else {
		require(C.fclose(stream.file) == 0, 'archive stream close failed')!
	}
}

pub fn (stream Stream) read(mut block []u8) !int {
	n := C.fread(block.data, 1, block.len, stream.file)
	require(C.ferror(stream.file) == 0, 'archive stream read failed')!
	return int(n)
}

pub fn gzip_sink(path string) !Stream {
	shell := 'gzip -9nc > ' + os_quote(path)
	stream := C.popen(shell.str, c'w')
	require(!isnil(stream), 'cannot start gzip')!
	return Stream{stream, true}
}

pub fn (stream Stream) write(block []u8) ! {
	require(C.fwrite(block.data, 1, block.len, stream.file) == block.len, 'archive stream write failed')!
}

pub fn (stream Stream) seek(offset i64) ! {
	require(!stream.pipe && C.fseek(stream.file, offset, C.SEEK_SET) == 0, 'archive stream seek failed')!
}

pub fn os_quote(value string) string {
	return "'" + value.replace("'", "'\\''") + "'"
}

pub fn redirected(argv []string, output string) ! {
	run(['sh', '-ec', 'target=$1; shift; exec "$@" > "$target"', 'vinix-redirect', output, ...argv])!
}

pub fn run_log(path string, argv []string) int {
	return os.exec(['sh', '-ec', 'target=$1; shift; exec "$@" > "$target" 2>&1', 'vinix-log', path,
		...argv]).exit_code
}

pub fn append_log(path string, argv []string) int {
	return os.exec(['sh', '-ec', 'log=$1; shift; exec "$@" >> "$log" 2>&1', 'vinix-log', path,
		...argv]).exit_code
}

pub fn same_bytes(left string, right string) !bool {
	left_size := os.file_size(left)
	if left_size != os.file_size(right) { return false }
	a := stream_file(left)!
	defer { a.close() or {} }
	b := stream_file(right)!
	defer { b.close() or {} }
	mut data_a := []u8{len: 64 * 1024}
	mut data_b := []u8{len: data_a.len}
	for {
		n := a.read(mut data_a)!
		m := b.read(mut data_b)!
		if n != m || data_a[..n] != data_b[..m] { return false }
		if n == 0 { return true }
	}
	return false
}
