import os
import portlib

fn test_release_input_contract() ! {
	work := portlib.tmp('vinix-inputs-test')!
	defer { os.rmdir_all(work) or {} }
	native := os.join_path(work, 'native')
	for name in ['bin/vinix-desktop', 'sbin/vinix-session', 'sbin/vinix-authd', 'sbin/vinix-system',
		'sbin/vinix-account'] {
		path := os.join_path(native, 'usr', name)
		os.mkdir_all(os.dir(path))!
		os.write_file_array(path, [u8(127), 69, 76, 70, 2, 1, ...[]u8{len: 12}, u8(183), 0])!
		os.chmod(path, 0o755)!
	}
	inputs := portlib.ReleaseInputs{
		arch:     'aarch64'
		native:   native
		output:   os.join_path(work, 'arm64')
		release:  'iso-fixture'
		commit:   'a'.repeat(40)
		repo:     os.join_path(work, 'repo')
		desktop:  os.join_path(work, 'desktop')
		graphics: os.join_path(work, 'graphics')
		auditor:  os.join_path(work, 'audit')
		pin:      'a'.repeat(40)
		coverage: os.join_path(work, 'coverage.tsv')
		prepared: os.join_path(work, 'previous-sidecar')
	}
	inputs.validate()!
	stage := os.join_path(work, 'stage')
	argv := inputs.stage_command(stage)
	assert argv[2].ends_with('/tools/stage-image.v')
	assert argv[6] == stage
	assert '--release=iso-fixture' in argv
	assert '--initramfs-only' in argv
	assert argv[argv.len - 4..] == ['--seed-client', inputs.graphics, '--archive-coverage',
		inputs.coverage]
	bundle := os.join_path(work, 'bundle')
	os.mkdir(stage)!
	os.mkdir(bundle)!
	os.write_file(os.join_path(stage, 'initramfs.tar'), 'initramfs')!
	name := 'vinix-x11-arm64.tar.gz'
	os.write_file(os.join_path(bundle, name), 'sidecar')!
	os.write_file(os.join_path(bundle, name + '.sha256'), portlib.receipt([name], bundle)!)!
	inputs.publish(bundle, stage)!
	assert os.read_file(os.join_path(inputs.output, 'build-info'))! == 'commit=${inputs.commit}\nrelease=iso-fixture\narch=arm64\n'
	names := ['build-info', 'initramfs.tar', name, name + '.sha256']
	assert os.read_file(os.join_path(inputs.output, 'SHA256SUMS'))! == portlib.receipt(names, inputs.output)!
	other := portlib.ReleaseInputs{ ...inputs, arch: 'x86_64', output: os.join_path(work, 'amd64') }
	other.validate() or {
		assert err.msg().contains('wrong ELF architecture')
		assert !os.exists(other.output)
		return
	}
	assert false, 'accepted an ARM program for x86_64'
}
