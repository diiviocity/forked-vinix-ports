module portlib

import crypto.sha256

#flag -larchive
#include <archive.h>
#include <archive_entry.h>

struct C.archive {}

struct C.archive_entry {}

fn C.archive_read_new() &C.archive
fn C.archive_read_support_filter_all(&C.archive) int
fn C.archive_read_support_format_tar(&C.archive) int
fn C.archive_read_set_options(&C.archive, &char) int
fn C.archive_read_open_filename(&C.archive, &char, uint) int
fn C.archive_read_next_header(&C.archive, &&C.archive_entry) int
fn C.archive_read_data(&C.archive, voidptr, uint) i64
fn C.archive_read_free(&C.archive) int
fn C.archive_error_string(&C.archive) &char
fn C.archive_entry_pathname(&C.archive_entry) &char
fn C.archive_entry_size(&C.archive_entry) i64
fn C.archive_entry_uid(&C.archive_entry) i64
fn C.archive_entry_gid(&C.archive_entry) i64
fn C.archive_entry_mode(&C.archive_entry) u32
fn C.archive_entry_symlink(&C.archive_entry) &char
fn C.archive_entry_hardlink(&C.archive_entry) &char

pub struct Archive {
	reader &C.archive = unsafe { nil }
	path   string
}

pub struct Member {
pub:
	name     string
	size     i64
	uid      i64
	gid      i64
	mode     u32
	link     string
	hardlink string
}

pub fn (m Member) regular() bool {
	return m.mode & 0o170000 == 0o100000 && m.hardlink == ''
}

pub fn (m Member) directory() bool {
	return m.mode & 0o170000 == 0o040000
}

pub fn (m Member) symlink() bool {
	return m.mode & 0o170000 == 0o120000
}

fn archive_string(ptr &char) string {
	return if isnil(ptr) { '' } else { unsafe { cstring_to_vstring(ptr) }.clone() }
}

pub fn open_archive(path string) !Archive {
	reader := C.archive_read_new()
	if isnil(reader) { return error('cannot allocate archive reader') }
	C.archive_read_support_filter_all(reader)
	C.archive_read_support_format_tar(reader)
	C.archive_read_set_options(reader, c'tar:read_concatenated_archives')
	if C.archive_read_open_filename(reader, path.str, 128 * 1024) != 0 {
		detail := archive_string(C.archive_error_string(reader))
		C.archive_read_free(reader)
		return error('${path}: ${detail}')
	}
	return Archive{reader, path}
}

fn (a Archive) failure() IError {
	return error('${a.path}: ${archive_string(C.archive_error_string(a.reader))}')
}

pub fn (a Archive) close() {
	C.archive_read_free(a.reader)
}

pub fn (a Archive) next() !(Member, bool) {
	mut entry := &C.archive_entry(unsafe { nil })
	status := C.archive_read_next_header(a.reader, &entry)
	if status == 1 { return Member{}, false }
	if status != 0 { return a.failure() }
	return Member{
		name:     archive_string(C.archive_entry_pathname(entry))
		size:     C.archive_entry_size(entry)
		uid:      C.archive_entry_uid(entry)
		gid:      C.archive_entry_gid(entry)
		mode:     C.archive_entry_mode(entry)
		link:     archive_string(C.archive_entry_symlink(entry))
		hardlink: archive_string(C.archive_entry_hardlink(entry))
	}, true
}

pub fn (a Archive) read(mut buffer []u8) !int {
	n := C.archive_read_data(a.reader, buffer.data, uint(buffer.len))
	if n < 0 { return a.failure() }
	return int(n)
}

pub fn (a Archive) read_bytes(length int) ![]u8 {
	mut buffer := []u8{len: length}
	mut total := 0
	for total < length {
		n := a.read(mut buffer[total..])!
		if n == 0 { break }
		total += n
	}
	return buffer[..total]
}

pub fn (a Archive) text(size i64) !string {
	require(size >= 0 && size <= 32 * 1024 * 1024, 'invalid archive metadata size')!
	data := a.read_bytes(int(size))!
	require(data.len == size, 'truncated archive metadata')!
	return data.bytestr()
}

pub fn (a Archive) digest() !string {
	mut digest := sha256.new()
	mut block := []u8{len: 1024 * 1024}
	for {
		n := a.read(mut block)!
		if n == 0 { break }
		digest.write(block[..n])!
	}
	return digest.sum([]u8{}).hex()
}
