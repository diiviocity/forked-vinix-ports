module main

import alpinecore
import os

// Resolve exactly as the Vinix release builder does, including its provider
// preferences. APK's origin field identifies split packages built from a
// single source. Source build dependencies come from the native recipes.
fn release_inputs(arch string, profile_file string, indexes []string) ! {
	if arch !in ['x86_64', 'aarch64'] {
		return error('unknown Vinix release architecture: ${arch}')
	}
	mut profiles := map[string][]string{}
	for line in os.read_lines(profile_file)! {
		if line == 'arch\tprofile\troot' || line.trim_space() == '' {
			continue
		}
		fields := line.split('\t')
		if fields.len != 3 || fields[0] !in ['both', 'x86_64', 'aarch64'] {
			return error('invalid profile row: ${line}')
		}
		if fields[0] in ['both', arch] {
			profiles[fields[1]] << fields[2]
		}
	}
	mut packages := []alpinecore.Package{}
	mut origins := map[string]string{}
	for i, path in indexes {
		body := os.read_file(path)!
		repository := ['main', 'community'][i]
		packages << alpinecore.parse_text(body, repository)!
		for record in body.split('\n\n') {
			mut name := ''
			mut origin := ''
			for field in record.split_into_lines() {
				if field.starts_with('P:') {
					name = field[2..]
				} else if field.starts_with('o:') {
					origin = field[2..]
				}
			}
			if name != '' && name !in origins {
				origins[name] = if origin == '' { name } else { origin }
			}
		}
	}
	mut names := profiles.keys()
	names.sort()
	mut applies := map[string][]string{}
	mut roots := []string{}
	for profile in names {
		roots << profiles[profile]
		for pkg in alpinecore.resolve(packages, profiles[profile])! {
			applies[pkg.name] << profile
		}
	}
	println('arch\tbinary\tversion\tsource\trepository\tprofiles')
	for pkg in alpinecore.resolve(packages, roots)! {
		println([arch, pkg.name, pkg.version, origins[pkg.name], pkg.repository,
			applies[pkg.name].join(',')].join('\t'))
	}
}

fn main() {
	if os.args.len != 5 {
		eprintln('usage: release-closure ARCH PROFILES.tsv MAIN-APKINDEX COMMUNITY-APKINDEX')
		exit(2)
	}
	release_inputs(os.args[1], os.args[2], os.args[3..]) or {
		eprintln(err)
		exit(1)
	}
}
