// Build long LLVM and Mesa targets on one shared worker.
module main

import os
import strconv
import time

#include <errno.h>
#include <sys/file.h>

fn C.flock(int, int) int

fn lock(fd int, operation int) ! {
	for C.flock(fd, operation) != 0 {
		if C.errno != C.EINTR {
			return os.last_error()
		}
	}
}

fn build(ninja string, directory string, targets []string) ! {
	mut child := os.new_process(ninja)
	mut args := ['-C', directory, '-j2']
	args << targets
	child.set_args(args)
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 {
		return error('Ninja exited with status ${child.code}')
	}
}

fn wait_for_space(fd int, directory string, minimum_mib u64) ! {
	if minimum_mib == 0 {
		return
	}
	mut reported := false
	for {
		// The bootstrap V's os.disk_usage takes ownership of its argument.
		disk := os.disk_usage(directory.clone())!
		available_mib := disk.available / (1024 * 1024)
		if available_mib >= minimum_mib {
			return
		}
		if !reported {
			eprintln('Waiting for ${minimum_mib} MiB of free space in ${directory}; ${available_mib} MiB available.')
			reported = true
		}
		lock(fd, C.LOCK_UN)!
		time.sleep(30 * time.second)
		lock(fd, C.LOCK_EX)!
	}
}

fn run(directory string, targets []string) ! {
	ninja := os.find_abs_path_of_executable('ninja')!
	shared := os.getenv('VINIX_BUILD_LOCK')
	if shared == '' {
		build(ninja, directory, targets)!
		return
	}
	fd := strconv.atoi(os.getenv('VINIX_BUILD_LOCK_FD'))!
	if fd < 3 || !os.is_abs_path(shared) {
		return error('set VINIX_BUILD_LOCK to an absolute file and VINIX_BUILD_LOCK_FD to its inherited open descriptor')
	}
	want := os.stat(shared)!
	have := os.stat('/proc/self/fd/${fd}')!
	if want.dev != have.dev || want.inode != have.inode {
		return error('inherited descriptor ${fd} does not refer to ${shared}')
	}
	seconds := strconv.atoi(os.getenv_opt('VINIX_BUILD_SLICE_SECONDS') or { '180' })!
	if seconds < 1 {
		return error('VINIX_BUILD_SLICE_SECONDS must be positive')
	}
	minimum_mib := strconv.parse_uint(os.getenv_opt('VINIX_BUILD_MIN_FREE_MIB') or { '0' }, 10, 64)!
	lock(fd, C.LOCK_EX)!
	mut query := [ninja, '-C', directory, '-t', 'inputs']
	query << targets
	inputs := os.exec(query)
	if inputs.exit_code != 0 {
		return error('Ninja could not resolve the requested build graph: ${inputs.output}')
	}
	// Use Ninja's dependency graph. Each batch finishes all prerequisite
	// generators and compiler invocations before another job gets the lock.
	objects := inputs.output.split_into_lines().filter(it.ends_with('.o'))
	mut since := time.sys_mono_now()
	for first := 0; first < objects.len; first += 8 {
		wait_for_space(fd, directory, minimum_mib)!
		end := if first + 8 < objects.len { first + 8 } else { objects.len }
		build(ninja, directory, objects[first..end])!
		if end < objects.len && time.sys_mono_now() - since >= u64(seconds) * 1_000_000_000 {
			println('Completed ${end}/${objects.len} object targets; yielding the worker lock.')
			lock(fd, C.LOCK_UN)!
			time.sleep(250 * time.millisecond)
			lock(fd, C.LOCK_EX)!
			since = time.sys_mono_now()
		}
	}
	// Ninja rechecks every dependency and performs the requested final links.
	// Its caller still owns the same locked file description for packaging.
	wait_for_space(fd, directory, minimum_mib)!
	build(ninja, directory, targets)!
}

fn main() {
	if os.args.len < 3 {
		eprintln('usage: vinix-ninja BUILD_DIRECTORY TARGET ...')
		exit(2)
	}
	run(os.args[1], os.args[2..]) or {
		eprintln(err)
		exit(1)
	}
}
