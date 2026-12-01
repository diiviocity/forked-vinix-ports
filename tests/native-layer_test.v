import crypto.sha256
import os
import portlib

struct Layer {
	work   string
	root   string
	source string
}

fn layer() !Layer {
	work := portlib.tmp('vinix-native-layer')!
	root := os.join_path(work, 'root')
	source := os.join_path(work, 'native')
	for tree in [root, source] { os.mkdir_all(os.join_path(tree, 'usr/bin'))! }
	os.write_file(os.join_path(root, 'usr/bin/pkg'), 'package-owned command')!
	return Layer{work, root, source}
}

fn (fixture Layer) rejected(phrase string, seeds []string) ! {
	portlib.native_layer(fixture.source, fixture.root, seeds) or {
		assert err.msg().contains(phrase)
		return
	}
	assert false, 'accepted an invalid native layer'
}

fn test_native_layer_preserves_package_paths_and_records_links() ! {
	fixture := layer()!
	defer { os.rmdir_all(fixture.work) or {} }
	binary := os.join_path(fixture.source, 'usr/bin/vinix-desktop')
	os.write_file(binary, 'native desktop')!
	os.chmod(binary, 0o755)!
	link := os.join_path(fixture.source, 'usr/bin/vinix-system-information')
	os.symlink('vinix-desktop', link)!
	os.mkdir_all(os.join_path(fixture.source, 'usr/libexec'))!
	fallback := 'usr/libexec/vinix-desktop-system'
	os.link(binary, os.join_path(fixture.source, fallback))!
	rows := portlib.native_layer(fixture.source, fixture.root, [])!
	installed := os.join_path(fixture.root, 'usr/bin/vinix-desktop')
	assert os.read_file(os.join_path(fixture.root, 'usr/bin/pkg'))! == 'package-owned command'
	assert portlib.mode(installed)! == 0o755
	assert os.lstat(installed)!.inode == os.lstat(os.join_path(fixture.root, fallback))!.inode
	assert os.lstat(installed)!.inode != os.lstat(binary)!.inode
	digest := sha256.hexhash('native desktop')
	assert rows.split_into_lines() == ['path\ttype\tmode\tsha256_or_link',
		'usr/bin/vinix-desktop\tfile\t0755\t${digest}',
		'usr/bin/vinix-system-information\tlink\t\tvinix-desktop',
		'${fallback}\tfile\t0755\t${digest}']
}

fn test_native_layer_rejects_reserved_paths_shadows_and_escaping_links() ! {
	fixture := layer()!
	defer { os.rmdir_all(fixture.work) or {} }
	package := os.join_path(fixture.source, 'usr/bin/pkg')
	os.write_file(package, 'shadow')!
	fixture.rejected('shadows a staged path', [])!
	assert os.read_file(os.join_path(fixture.root, 'usr/bin/pkg'))! == 'package-owned command'
	os.rm(package)!
	x11 := os.join_path(fixture.work, 'graphics')
	os.mkdir_all(os.join_path(x11, 'usr/bin'))!
	owner := os.join_path(x11, 'usr/bin/Xvfb-glx')
	os.write_file(owner, 'packaged Xvfb')!
	shadow := os.join_path(fixture.source, 'usr/bin/Xvfb-glx')
	os.symlink('vinix-desktop', shadow)!
	fixture.rejected("seed client's /usr/bin/Xvfb-glx", [x11])!
	assert os.read_file(owner)! == 'packaged Xvfb'
	assert !os.is_link(os.join_path(fixture.root, 'usr/bin/Xvfb-glx'))
	os.rm(shadow)!
	source_share := os.join_path(fixture.source, 'usr/share')
	os.symlink('bin', os.join_path(fixture.root, 'usr/share'))!
	os.mkdir(source_share)!
	os.write_file(os.join_path(source_share, 'new-file'), '')!
	fixture.rejected('directory shadows a staged file', [])!
	assert !os.exists(os.join_path(fixture.root, 'usr/bin/new-file'))
	os.rmdir_all(source_share)!
	admin := os.join_path(fixture.source, 'var')
	os.mkdir_all(os.join_path(admin, 'lib/vpac'))!
	fixture.rejected('reserved path', [])!
	assert !os.exists(os.join_path(fixture.root, 'var/lib/vpac'))
	os.rmdir_all(admin)!
	escape := os.join_path(fixture.source, 'usr/bin/vinix-desktop')
	os.symlink('../../../outside', escape)!
	fixture.rejected('leaves the guest root', [])!
	assert !os.is_link(os.join_path(fixture.root, 'usr/bin/vinix-desktop'))
}
