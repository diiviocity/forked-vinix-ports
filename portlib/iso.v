module portlib

import os

pub fn verify_initramfs(prepared string, input []string, piped bool) !string {
	checksum := sha(prepared)!
	identity := checksum[..16]
	expected := stream_file(prepared)!
	defer { expected.close() or {} }
	mut payload_end := i64(0)
	mut header := []u8{len: 512}
	for {
		require(expected.read(mut header)! == 512, 'missing tar end marker')!
		if header.all(it == 0) { break }
		entry := tar_header(header)!
		require(entry.name !in ['./.vinix-image-id', '.vinix-image-id'], 'prepared tar already contains an image identity')!
		payload_end += 512 + padded(entry.size)
		expected.seek(payload_end)!
	}
	expected.seek(payload_end)!
	tar_end(expected)!
	expected.seek(0)!

	comment := 'vinix-image-id=${identity}\x00'
	header_length := 10 + comment.len
	raw := if piped {
		stream_command(['sh', '-ec', 'length=$1; shift; "$@" | head -c "$length"', 'vinix-iso-header',
			header_length.str(), ...input])!
	} else {
		stream_file(input[0])!
	}
	mut prefix := []u8{len: header_length}
	count := raw.read(mut prefix) or {
		raw.close() or {}
		return err
	}
	raw.close()!
	require(count == prefix.len && prefix[..4] == [u8(31), 139, 8, 16] && prefix[10..].bytestr() == comment,
		'ISO gzip header has the wrong image identity')!

	actual := if piped {
		stream_command(['bash', '-euo', 'pipefail', '-c', '"$@" | gzip -dc', 'vinix-iso-gzip',
			...input])!
	} else {
		stream_command(['gzip', '-dc', '--', input[0]])!
	}
	mut success := false
	defer { if !success { actual.close() or {} } }
	mut offset := i64(0)
	mut old := []u8{len: 1024 * 1024}
	mut new := []u8{len: old.len}
	for offset < payload_end {
		length := int(if payload_end - offset < old.len {
			payload_end - offset
		} else {
			i64(old.len)
		})
		n := expected.read(mut old[..length])!
		require(n == length && actual.read(mut new[..length])! == length && old[..length] == new[..length],
			'ISO initramfs differs from the prepared tar near byte ${offset}')!
		offset += length
	}
	require(actual.read(mut header)! == 512, 'missing appended image identity entry')!
	entry := tar_header(header)!
	identity_entry := identity + '\n'
	require(entry.name == './.vinix-image-id' && entry.kind in [u8(0), 48] && entry.size == identity_entry.len,
		'expected one appended image identity entry')!
	require(actual.read(mut header)! == 512 && header[..identity_entry.len].bytestr() == identity_entry
		&& header[identity_entry.len..].all(it == 0), 'ISO tar has the wrong image identity')!
	tar_end(actual)!
	success = true
	actual.close()!
	return checksum
}

fn tar_end(stream Stream) ! {
	mut chunk := []u8{len: 1024 * 1024}
	require(stream.read(mut chunk[..1024])! == 1024 && chunk[..1024].all(it == 0), 'missing tar end marker')!
	for {
		n := stream.read(mut chunk)!
		if n == 0 { return }
		require(chunk[..n].all(it == 0), 'unexpected data after the tar end marker')!
	}
}

pub fn verify_iso(prepared string, iso string, streaming bool) !string {
	image := real(iso)!
	if streaming {
		return verify_initramfs(prepared, ['bsdtar', '-xOf', image, 'boot/initramfs.tar.gz'], true)
	}
	work := tmp('vinix-iso-initramfs')!
	defer { os.rmdir_all(work) or {} }
	embedded := os.join_path(work, 'initramfs.tar.gz')
	command(['xorriso', '-osirrox', 'on', '-indev', image, '-extract', '/boot/initramfs.tar.gz',
		embedded])!
	return verify_initramfs(prepared, [embedded], false)
}
