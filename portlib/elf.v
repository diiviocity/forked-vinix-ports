module portlib

import encoding.binary
import os

pub fn (archive Archive) extract(path string, prefix []u8) ! {
	mut out := os.create(path)!
	defer { out.close() }
	out.write(prefix)!
	mut block := []u8{len: 128 * 1024}
	for {
		n := archive.read(mut block)!
		if n == 0 { break }
		out.write(block[..n])!
	}
}

pub fn is_elf(magic []u8) bool { return magic == [u8(127), 69, 76, 70] }

pub fn column_symbol(columns []string) bool {
	if columns.len < 8 || !columns[0].ends_with(':') { return false }
	number := columns[0][..columns[0].len - 1]
	return number != '' && number.bytes().all(it >= 48 && it <= 57)
}

pub fn elf_tag(report string, tag string) []string {
	mut values := []string{}
	for line in report.split_into_lines() {
		if !line.contains('(' + tag + ')') { continue }
		_, tail := line.split_once('[') or { continue }
		values << tail.all_before(']')
	}
	return values
}

pub struct Interpreter {
pub:
	path string
	kind u16
}

pub fn elf_interpreter(path string) !Interpreter {
	mut file := os.open(path)!
	defer { file.close() }
	header := file.read_bytes(64)
	if header.len < 4 || !is_elf(header[..4]) { return Interpreter{} }
	require(header.len == 64 && header[4..6] == [u8(2), 1], 'unexpected ELF header in ${path}')!
	kind := binary.little_endian_u16(header[16..])
	if kind !in [u16(2), 3] { return Interpreter{} }
	offset := binary.little_endian_u64(header[32..])
	stride := binary.little_endian_u16(header[54..])
	count := binary.little_endian_u16(header[56..])
	size := os.file_size(path)
	require(stride == 56 && offset <= size && u64(count) * stride <= size - offset, 'invalid ELF program headers in ${path}')!
	file.seek(i64(offset), .start)!
	for _ in 0 .. int(count) {
		program := file.read_bytes(56)
		require(program.len == 56, 'truncated ELF program headers in ${path}')!
		if binary.little_endian_u32(program) != 3 { continue }
		position := binary.little_endian_u64(program[8..])
		length := binary.little_endian_u64(program[32..])
		require(length >= 2 && length <= 4096 && position <= size && length <= size - position, 'invalid ELF interpreter in ${path}')!
		file.seek(i64(position), .start)!
		raw := file.read_bytes(int(length))
		require(raw.len == length && raw.last() == 0, 'truncated ELF interpreter in ${path}')!
		return Interpreter{raw[..raw.len - 1].bytestr(), kind}
	}
	return Interpreter{}
}

pub fn package_owners(client string) !map[string]string {
	dir := os.join_path(client, 'db/local')
	mut owners := map[string]string{}
	for name in os.ls(dir)! {
		path := os.join_path(dir, name)
		desc_path := os.join_path(path, 'desc')
		if !os.is_file(desc_path) { continue }
		package := desc(os.read_file(desc_path)!)['NAME']
		require(package != '', 'missing package name at ${desc_path}')!
		for file in desc(os.read_file(os.join_path(path, 'files'))!)['FILES'].split_into_lines() {
			if file.ends_with('/') { continue }
			require(file !in owners, 'duplicate owner for ${file}')!
			owners[file] = package
		}
	}
	return owners
}

pub fn walk_regular(dir string, relative string, mut files []string) ! {
	mut names := os.ls(os.join_path(dir, relative))!
	names.sort()
	for name in names {
		path := if relative == '' { name } else { relative + '/' + name }
		mode_bits := os.lstat(os.join_path(dir, path))!.mode
		match mode_bits & 0o170000 {
			0o040000 { walk_regular(dir, path, mut files)! }
			0o100000 { files << path }
			else {}
		}
	}
}
