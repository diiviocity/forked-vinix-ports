// Configure LLVM's shared runtime or Mesa development headers for the signed SDK.
module main

import os

fn configure(version string, source string, build string) ! {
	major := version.all_before('.')
	if version !in ['17.0.6', '19.1.4'] {
		return error('unsupported LLVM release ${version}')
	}
	arch := os.getenv_opt('VPAC_TARGET_ARCH') or { os.uname().machine }
	backend := match arch {
		'x86_64' { 'X86' }
		'aarch64' { 'AArch64' }
		else { return error('unsupported LLVM target ${arch}') }
	}
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	if !os.is_abs_path(root) {
		return error('set VPAC_MAKEPKG_ROOT to the installed SDK')
	}
	name := if major == '17' { 'llvm17-tblgen' } else { 'llvm-tblgen' }
	tablegen := os.getenv_opt('LLVM_TABLEGEN') or { os.find_abs_path_of_executable(name)! }
	report := os.exec([tablegen, '--version'])
	if report.exit_code != 0 || !report.output.split_into_lines().any(it.trim_space() == 'LLVM version ' + version) {
		return error('LLVM_TABLEGEN needs a native ${version} TableGen: ${report.output}')
	}
	// Both supported LLVM releases let the full native TableGen service the
	// headers-only generator as well. Cross builds never execute a target tool.
	mut opts := [source, build, '-DCMAKE_INSTALL_PREFIX=/usr/lib/llvm' + major,
		'-DCMAKE_C_FLAGS_RELEASE=-O1 -g0 -DNDEBUG', '-DCMAKE_CXX_FLAGS_RELEASE=-O1 -g0 -DNDEBUG',
		'-DLLVM_TABLEGEN=' + tablegen, '-DLLVM_HEADERS_TABLEGEN=' + tablegen,
		'-DLLVM_HOST_TRIPLE=' + arch + '-linux-musl',
		'-DLLVM_DEFAULT_TARGET_TRIPLE=' + arch + '-linux-musl',
		'-DLLVM_TARGETS_TO_BUILD=' + backend + ';AMDGPU', '-DLLVM_NATIVE_ARCH=' + backend,
		'-DLLVM_USE_LINKER=lld', '-DLLVM_PARALLEL_LINK_JOBS=1', '-DLLVM_BUILD_LLVM_DYLIB=ON',
		'-DLLVM_LINK_LLVM_DYLIB=ON', '-DLLVM_ENABLE_EH=ON', '-DLLVM_ENABLE_RTTI=ON',
		'-DLLVM_ENABLE_FFI=ON', '-DFFI_INCLUDE_DIR=' + root + '/usr/include',
		'-DLLVM_ENABLE_ZLIB=FORCE_ON', '-DLLVM_ENABLE_ZSTD=FORCE_ON', '-DLLVM_ENABLE_LIBXML2=FORCE_ON',
		'-DLLVM_ENABLE_TERMINFO=OFF', '-DLLVM_ENABLE_LIBEDIT=OFF', '-DLLVM_ENABLE_CURL=OFF',
		'-DLLVM_INCLUDE_TESTS=OFF', '-DLLVM_INCLUDE_BENCHMARKS=OFF', '-DLLVM_INCLUDE_EXAMPLES=OFF',
		'-DLLVM_INCLUDE_DOCS=OFF', '-DLLVM_APPEND_VC_REV=OFF', '-DLLVM_ENABLE_ASSERTIONS=OFF']
	// A matching native llvm-config avoids a second host LLVM build when
	// building the target development package's relocatable llvm-config.
	config := os.getenv_opt('LLVM_CONFIG_PATH') or {
		os.join_path(os.dir(os.real_path(tablegen)), 'llvm-config')
	}
	if os.is_file(config) || os.getenv('LLVM_CONFIG_PATH') != '' {
		result := os.exec([config, '--version'])
		if result.exit_code != 0 || result.output.trim_space() != version {
			return error('expected native llvm-config ${version} at ${config}: ${result.output}')
		}
		opts << '-DLLVM_CONFIG_PATH=' + config
	}
	os.execvp('vinix-cmake', opts)!
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: vinix-llvm VERSION LLVM_SOURCE_DIR BUILD_DIR')
		exit(2)
	}
	configure(os.args[1], os.args[2], os.args[3]) or {
		eprintln(err)
		exit(1)
	}
}
