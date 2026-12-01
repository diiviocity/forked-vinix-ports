module portlib

import os
import strconv

pub struct TarHeader {
pub:
	name string
	size i64
	kind u8
}

pub fn padded(size i64) i64 { return (size + 511) / 512 * 512 }

pub fn tar_header(data []u8) !TarHeader {
	require(data.len == 512, 'truncated tar header')!
	mut checksum := 0
	for i, value in data {
		checksum += if i >= 148 && i < 156 { 32 } else { int(value) }
	}
	require(i64(checksum) == tar_number(data[148..156])!, 'bad tar header checksum')!
	name := tar_field(data[..100])
	prefix := if data[257..263].bytestr() == 'ustar\x00' { tar_field(data[345..500]) } else { '' }
	full := if prefix == '' { name } else { prefix + '/' + name }
	return TarHeader{full, tar_number(data[124..136])!, data[156]}
}

fn tar_number(field []u8) !i64 {
	if field[0] == 128 {
		mut number := i64(0)
		for digit in field[1..] {
			require(number <= (max_i64 - i64(digit)) / 256, 'oversized tar entry')!
			number = number * 256 + digit
		}
		return number
	}
	text := tar_field(field).trim_space()
	if text == '' { return 0 }
	value := strconv.parse_int(text, 8, 64)!
	require(value >= 0 && value <= max_i64 - 511, 'invalid tar number')!
	return value
}

fn tar_field(field []u8) string { return field.bytestr().all_before('\x00') }

fn put_field(mut data []u8, offset int, width int, value string) ! {
	require(value.len <= width, 'entry does not fit in USTAR: ${value}')!
	copy(mut data[offset..offset + width], value.bytes())
}

fn bundle_header(name string, info os.Stat, kind u8, size i64, target string) ![]u8 {
	mut data := []u8{len: 512}
	mut path := name
	mut prefix := ''
	if name.len > 100 {
		for i, ch in name {
			if ch == 47 && i <= 155 && name.len - i - 1 <= 100 && i < name.len - 1 {
				prefix = name[..i]
				path = name[i + 1..]
				break
			}
		}
	}
	put_field(mut data, 0, 100, path)!
	put_field(mut data, 345, 155, prefix)!
	file_mode := info.mode & 0o7777
	put_field(mut data, 100, 8, '${file_mode:07o}\x00')!
	put_field(mut data, 108, 8, '0000000\x00')!
	put_field(mut data, 116, 8, '0000000\x00')!
	put_field(mut data, 124, 12, '${size:011o}\x00')!
	require(info.mtime >= 0, 'negative modification time for ${name}')!
	put_field(mut data, 136, 12, '${info.mtime:011o}\x00')!
	put_field(mut data, 148, 8, '        ')!
	data[156] = kind
	put_field(mut data, 157, 100, target)!
	put_field(mut data, 257, 8, 'ustar\x0000')!
	put_field(mut data, 265, 32, 'root')!
	put_field(mut data, 297, 32, 'root')!
	mut checksum := 0
	for value in data { checksum += int(value) }
	put_field(mut data, 148, 8, '${checksum:06o}\x00 ')!
	return data
}

fn payload_chunk(stream Stream, compare bool, data []u8) ! {
	if compare {
		mut incoming := []u8{len: data.len}
		require(stream.read(mut incoming)! == data.len && incoming == data, 'prepared X11 archive differs from the audited overlay')!
	} else {
		stream.write(data)!
	}
}

pub fn bundle_payload(full string, paths []string, archive string, prepared bool) ! {
	stream := if prepared {
		stream_command(['gzip', '-dc', '--', archive])!
	} else {
		gzip_sink(archive)!
	}
	mut done := false
	defer {
		if !done { stream.close() or {} }
	}
	mut inodes := map[string]string{}
	mut written := i64(0)
	mut chunk := []u8{len: 512 * 1024}
	for path in paths {
		file := os.join_path(full, path)
		info := os.lstat(file)!
		mut name := './' + path
		mut kind := u8(48)
		mut target := ''
		mut size := i64(0)
		match info.mode & 0o170000 {
			0o040000 {
				name += '/'
				kind = 53
			}
			0o120000 {
				kind = 50
				target = os.readlink(file)!
			}
			0o100000 {
				inode := '${info.dev}:${info.inode}'
				if info.nlink > 1 && inode in inodes {
					kind = 49
					target = inodes[inode]
				} else {
					size = i64(info.size)
					if info.nlink > 1 { inodes[inode] = name }
				}
			}
			else { return error('unexpected sidecar entry type for /${path}') }
		}
		payload_chunk(stream, prepared, bundle_header(name, info, kind, size, target)!)!
		written += 512 + padded(size)
		if size > 0 {
			mut source := os.open(file)!
			defer { source.close() }
			mut remaining := size
			for remaining > 0 {
				count := if remaining > chunk.len { chunk.len } else { int(remaining) }
				n := source.read(mut chunk[..count])!
				payload_chunk(stream, prepared, chunk[..n])!
				remaining -= n
			}
			payload_chunk(stream, prepared, []u8{len: int(padded(size) - size)})!
		}
	}
	// The release format uses twenty 512-byte blocks per tar record.
	written += 1024
	payload_chunk(stream, prepared, []u8{len: 1024 + int((10240 - written % 10240) % 10240)})!
	if prepared {
		mut extra := []u8{len: 1}
		require(stream.read(mut extra)! == 0, 'prepared X11 archive contains extra data')!
	}
	done = true
	stream.close()!
}
