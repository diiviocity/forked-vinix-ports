import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'layout.v ROOT [--periodic]', 1, 1, ['periodic'], [])!
	root := options.pos[0]
	for path, mode in {
		'tmp':        0o1777
		'var/tmp':    0o1777
		'root':       0o700
		'etc/shadow': 0o600
		'etc/passwd': 0o644
		'etc/group':  0o644
	} {
		portlib.require(portlib.mode(os.join_path(root, path))! == mode, 'incorrect mode on ${path}')!
	}
	for path in ['dev/pts', 'dev/shm', 'proc', 'sys', 'home', 'run/lock', 'var/lib', 'etc/profile.d'] {
		info := os.lstat(os.join_path(root, path))!
		portlib.require(info.mode & 0o170000 == 0o040000, 'directory missing at ${path}')!
	}
	for path, target in {
		'var/run':  '../run'
		'var/lock': '../run/lock'
		'etc/mtab': '/proc/mounts'
	} {
		portlib.require(os.readlink(os.join_path(root, path))! == target, 'unexpected link at ${path}')!
	}
	for path, entry in {
		'etc/passwd':   'root:x:0:0:root:/root:/bin/sh'
		'etc/group':    'root:x:0:'
		'etc/hostname': 'vinix'
		'etc/shells':   '/bin/sh'
	} {
		portlib.require(entry in os.read_lines(os.join_path(root, path))!, 'missing ${entry} in ${path}')!
	}
	for path, expected in {
		'etc/services':  ['domain 53/udp', 'ssh 22/tcp']
		'etc/protocols': ['tcp 6', 'udp 17']
	} {
		mut entries := []string{}
		for line in os.read_lines(os.join_path(root, path))! {
			fields := line.all_before('#').fields()
			if fields.len >= 2 { entries << fields[..2].join(' ') }
		}
		for entry in expected { portlib.require(entry in entries, 'missing ${entry} in ${path}')! }
	}
	println('Vinix directories, modes, links, accounts and service/protocol registries passed')
	if options.has('periodic') { periodic(root)! }
}

fn periodic(root string) ! {
	cron := os.join_path(root, 'var/spool/cron/crontabs')
	portlib.require(os.readlink(cron)! == '../../../etc/crontabs', 'wrong cron spool')!
	portlib.require(os.readlink(os.join_path(root, 'var/spool/mail'))! == '../mail' && os.is_dir(os.join_path(root, 'var/mail')), 'wrong mail spool')!
	portlib.require(os.stat(os.join_path(cron, 'root'))!.mode & 0o7777 == 0o600, 'root crontab is not private')!
	mut schedule := {
		'15min':   '*/15 * * * *'
		'hourly':  '0 * * * *'
		'daily':   '0 2 * * *'
		'weekly':  '0 3 * * 6'
		'monthly': '0 5 1 * *'
	}
	jobs := os.read_lines(os.join_path(cron, 'root'))!.filter(it != '' && !it.starts_with('#'))
	portlib.require(jobs.len == schedule.len, 'unexpected number of cron schedules')!
	for line in jobs {
		job := line.fields()
		portlib.require(job.len == 7 && job[5] == 'run-parts' && job[6].starts_with('/etc/periodic/')
			&& os.is_dir(os.join_path(root, job[6][1..])), 'invalid scheduled task')!
		period := job[6]['/etc/periodic/'.len..]
		portlib.require(schedule[period] == job[..5].join(' '), 'incorrect interval for ${period}')!
		schedule.delete(period)
	}
	mut mounts := map[string]bool{}
	for line in os.read_lines(os.join_path(root, 'etc/fstab'))! {
		if line == '' || line.starts_with('#') { continue }
		fields := line.fields()
		portlib.require(fields.len == 6 && fields[0].starts_with('/dev/') && fields[1].starts_with('/')
			&& os.is_dir(os.join_path(root, fields[1][1..])) && 'noauto' in fields[3].split(','), 'invalid removable-media mount')!
		mounts[fields[1]] = true
	}
	portlib.require(portlib.keys(mounts) == ['/media/cdrom', '/media/usb'], 'missing removable-media mount')!
	for env, wanted in {
		'':       'C.UTF-8 UTF-8 C'
		'custom': 'custom UTF-8 other'
	} {
		mut cmd := ['env', '-i']
		if env != '' { cmd << ['LANG=custom', 'LC_COLLATE=other'] }
		cmd << ['/bin/sh', '-c', '. "$1"; echo "$LANG $CHARSET $LC_COLLATE"', 'sh',
			os.join_path(root, 'etc/profile.d/20locale.sh')]
		portlib.require(portlib.command(cmd)!.trim_space() == wanted, "locale profile overwrote the caller's environment")!
	}
}
