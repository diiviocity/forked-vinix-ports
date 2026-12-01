import os
import portlib
import strings

fn dependency(value string) string {
	for i, ch in value {
		if ch in [u8(60), 61, 62, 126] { return value[..i] }
	}
	return value
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'index-dependencies.v INVENTORY IMAGE_NEEDED X11_NEEDED OUTPUT', 4, 4, [], [])!
	inventory := options.pos[0]
	rows := portlib.tsv(os.join_path(inventory, 'all.tsv'))!.filter(it['repository'] in [
		'main',
		'community',
	])
	portlib.require(rows.len > 0 && rows.all(it['arch'] == rows[0]['arch']), 'expected one input architecture')!
	arch := rows[0]['arch']
	mut selected := map[string]bool{}
	for row in rows {
		selected[[row['repository'], row['binary'], row['version']].join('\t')] = true
	}
	mut packages := map[string][]string{}
	mut parents := map[string]map[string]bool{}
	for repo in ['main', 'community'] {
		for record in os.read_file(os.join_path(inventory, repo + '.APKINDEX'))!.trim_space().split('\n\n') {
			mut fields := map[string]string{}
			for line in record.split_into_lines() {
				key, value := line.split_once(':') or { return error('invalid APKINDEX entry') }
				fields[key] = value
			}
			name := fields['P']
			key := [repo, name, fields['V']].join('\t')
			if key !in selected { continue }
			portlib.require(key !in packages && fields['A'] in [arch, 'noarch'], 'ambiguous or foreign index record for ${key}')!
			packages[key] = fields['p'].fields().map(dependency(it))
			for need in fields['D'].fields() { parents[dependency(need)][name] = true }
		}
	}
	missing := portlib.keys(selected).filter(it !in packages)
	portlib.require(missing.len == 0, 'input rows missing from APKINDEX: ${missing}')!
	mut consumers := map[string]map[string]bool{}
	for i, layer in ['image', 'x11'] {
		for row in portlib.tsv(options.pos[i + 1])! {
			for file in row['needed'].split(',') {
				if file != '' { consumers[file][layer + '/' + row['release_path']] = true }
			}
		}
	}
	mut table := strings.new_builder(4096)
	table.write_string(portlib.tsv_row(['package', 'origin', 'profiles', 'provided_sonames',
		'index_requesters', 'release_elf_consumers']))
	for row in rows {
		name := row['binary']
		provided := packages[[row['repository'], name, row['version']].join('\t')]
		mut sonames := map[string]bool{}
		mut users := map[string]bool{}
		mut executables := map[string]bool{}
		for alias in [...provided, name] {
			for parent in parents[alias].keys() { if parent != name { users[parent] = true } }
			if alias.starts_with('so:') {
				soname := alias[3..]
				sonames[soname] = true
				for path in consumers[soname].keys() { executables[path] = true }
			}
		}
		table.write_string(portlib.tsv_row([name, row['source'], row['profiles'],
			portlib.keys(sonames).join(','), portlib.keys(users).join(','),
			portlib.keys(executables).join(',')]))
	}
	portlib.write_new(options.pos[3], table.str())!
}
