module portlib

import os

pub struct ReleaseInputs {
pub:
	arch     string
	repo     string
	desktop  string
	graphics string
	native   string
	auditor  string
	output   string
	pin      string
	commit   string
	release  string
	coverage string
	prepared string
}

fn alphanumeric(value u8) bool {
	return (value >= 48 && value <= 57) || (value >= 65 && value <= 90) || (value >= 97 && value <= 122)
}

pub fn (inputs ReleaseInputs) validate() ! {
	require(!exists(inputs.output), 'output already exists: ${inputs.output}')!
	require(inputs.commit.len == 40 && inputs.commit.bytes().all((it >= 48 && it <= 57) || (it >= 97 && it <= 102)),
		'expected the full Vinix source commit')!
	require(inputs.release == '' || (alphanumeric(inputs.release[0])
		&& inputs.release.bytes().all(alphanumeric(it) || it in [u8(45), 46, 95])),
		'invalid Vinix release tag')!
	machine := if inputs.arch == 'x86_64' { 62 } else { 183 }
	for program in ['usr/bin/vinix-desktop', 'usr/sbin/vinix-account', 'usr/sbin/vinix-authd',
		'usr/sbin/vinix-session', 'usr/sbin/vinix-system'] {
		path := os.join_path(inputs.native, program)
		require(!os.is_link(path) && os.is_file(path) && os.is_executable(path),
			'native layer is missing executable /${program}')!
		mut file := os.open(path)!
		defer { file.close() }
		header := file.read_bytes(20)
		require(header.len == 20 && header[..6] == [u8(127), 69, 76, 70, 2, 1]
			&& int(header[18]) + int(header[19]) * 256 == machine,
			'native layer executable has the wrong ELF architecture: /${program}')!
	}
}

pub fn (inputs ReleaseInputs) stage_command(stage string) []string {
	mut argv := [...tool('tools/stage-image.v'), inputs.arch, inputs.desktop, inputs.repo, stage,
		inputs.auditor, inputs.pin, '--native-layer', inputs.native, '--initramfs-only',
		'--release=${inputs.release}', '--seed-client', inputs.graphics]
	if inputs.coverage != '' { argv << ['--archive-coverage', inputs.coverage] }
	return argv
}

pub fn (inputs ReleaseInputs) publish(bundle string, stage string) ! {
	arch := if inputs.arch == 'x86_64' { 'amd64' } else { 'arm64' }
	os.rename(os.join_path(stage, 'initramfs.tar'), os.join_path(bundle, 'initramfs.tar'))!
	os.write_file(os.join_path(bundle, 'build-info'), 'commit=${inputs.commit}\nrelease=${inputs.release}\narch=${arch}\n')!
	mut assets := os.ls(bundle)!
	assets.sort()
	write_new(os.join_path(bundle, 'SHA256SUMS'), receipt(assets, bundle)!)!
	os.rename(bundle, inputs.output)!
}

pub fn (inputs ReleaseInputs) assemble() ! {
	inputs.validate()!
	work := temp_at(os.dir(inputs.output), '.ports-inputs')!
	defer { os.rmdir_all(work) or {} }
	bundle := os.join_path(work, 'bundle')
	stage := os.join_path(work, 'image')
	bundle_x11(inputs.arch, inputs.desktop, inputs.graphics, inputs.auditor, bundle, inputs.prepared)!
	run(inputs.stage_command(stage))!
	inputs.publish(bundle, stage)!
}
