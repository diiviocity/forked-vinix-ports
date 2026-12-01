import os
import portlib

fn tar(path string, root string, names []string) ! {
	portlib.run(['tar', '--format=ustar', '-cf', path, '-C', root, ...names])!
}

fn embed(path string, payload string, identity string) ! {
	compressed := payload + '.gz'
	portlib.redirected(['gzip', '-nc', '--', payload], compressed)!
	mut bytes := os.read_bytes(compressed)!
	bytes[3] = 16
	bytes.insert(10, ('vinix-image-id=' + identity + '\x00').bytes())
	os.write_file_array(path, bytes)!
}

fn rejected(prepared string, input string, wanted string) ! {
	portlib.verify_initramfs(prepared, [input], false) or {
		assert err.msg().contains(wanted)
		return
	}
	assert false, 'accepted a mismatched release initramfs'
}

fn test_initramfs_integrity() ! {
	work := portlib.tmp('vinix-iso-test')!
	defer { os.rmdir_all(work) or {} }
	root := os.join_path(work, 'root')
	os.mkdir_all(os.join_path(root, 'usr/bin'))!
	prepared := os.join_path(work, 'prepared.tar')
	payload := os.join_path(work, 'payload.tar')
	embedded := os.join_path(work, 'boot.tar.gz')
	pkg := os.join_path(root, 'usr/bin/pkg')
	marker := os.join_path(root, '.vinix-image-id')
	os.write_file(pkg, 'installed package payload\n')!
	tar(prepared, root, ['./usr/bin/pkg'])!
	checksum := portlib.sha(prepared)!
	identity := checksum[..16]
	os.write_file(marker, identity + '\n')!
	tar(payload, root, ['./usr/bin/pkg', './.vinix-image-id'])!
	embed(embedded, payload, identity)!
	assert portlib.verify_initramfs(prepared, [embedded], false)! == checksum
	assert portlib.verify_initramfs(prepared, ['cat', embedded], true)! == checksum
	embed(embedded, payload, '0'.repeat(16))!
	rejected(prepared, embedded, 'gzip header')!
	os.write_file(marker, '0'.repeat(16) + '\n')!
	tar(payload, root, ['./usr/bin/pkg', './.vinix-image-id'])!
	embed(embedded, payload, identity)!
	rejected(prepared, embedded, 'ISO tar')!
	os.write_file(marker, identity + '\n')!
	os.write_file(os.join_path(root, 'extra'), 'unexpected')!
	tar(payload, root, ['./usr/bin/pkg', './.vinix-image-id', './extra'])!
	embed(embedded, payload, identity)!
	rejected(prepared, embedded, 'missing tar end marker')!
	os.write_file(pkg, 'changed package payload\n')!
	tar(payload, root, ['./usr/bin/pkg', './.vinix-image-id'])!
	embed(embedded, payload, identity)!
	rejected(prepared, embedded, 'differs from the prepared tar')!
}
