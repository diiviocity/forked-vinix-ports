// Match a Vinix source plan to receipted native package archives.
module main

import os
import portlib
import strings

struct Candidate {
	path     string
	checksum string
}

fn pool_candidates(pool string, arch string) ![]Candidate {
	mut entries := []Candidate{}
	if pool.ends_with('.tsv') {
		for row in portlib.tsv(pool)! {
			filename := row['archive']
			if row['arch'] in [arch, 'any'] && portlib.basename_ok(filename) {
				entries << Candidate{os.join_path(os.dir(pool), arch, filename), row['sha256']}
			}
		}
		return entries
	}
	mut receipts := if os.is_dir(pool) { os.glob(os.join_path(pool, '*.sha256'))! } else { [pool] }
	receipts.sort()
	for receipt in receipts {
		for line in os.read_lines(receipt)! {
			parts := line.fields()
			if parts.len < 2 || !portlib.digest_ok(parts[0]) { continue }
			name := line.trim_space()[parts[0].len..].trim_space().trim_left('*')
			if name.ends_with('.pkg.tar.zst') && portlib.basename_ok(name) {
				entries << Candidate{os.join_path(os.dir(receipt), name), parts[0]}
			}
		}
	}
	return entries
}

fn verify(c Candidate, name string, version string, arch string, recipe_hash string) string {
	if !os.is_file(c.path) { return 'archive-missing' }
	if (portlib.sha(c.path) or { return 'unreadable-archive' }) != c.checksum {
		return 'checksum-mismatch'
	}
	pkg := portlib.metadata(portlib.command(['bsdtar', '-xOf', c.path, '.PKGINFO']) or { return 'unreadable-archive' })
	if pkg['pkgname'] != [name] || pkg['pkgver'] != [version] || pkg['arch'] !in [
		[arch],
		['any'],
	]
		|| os.file_name(c.path) != '${name}-${version}-${pkg['arch'][0]}.pkg.tar.zst' {
		return 'package-metadata-mismatch'
	}
	info := portlib.metadata(portlib.command(['bsdtar', '-xOf', c.path, '.BUILDINFO']) or { return 'unreadable-archive' })
	return if info['pkgbuild_sha256sum'] == [recipe_hash] { 'verified' } else { 'recipe-mismatch' }
}

struct Resolution {
	state       string
	archive     string
	archive_sha string
	recipe_sha  string
}

fn scan() ! {
	a := portlib.args(os.args[1..], 'release-archives ARCH ORDER RECIPES NEW_OUTPUT POOL... [--extra-recipe FILE]...',
		5, -1, [], ['extra-recipe'])!
	arch := portlib.architecture(a.pos[0])!
	packages := portlib.tsv(a.pos[1])!
	mut candidates := map[string][]Candidate{}
	for pool in a.pos[4..] {
		for c in pool_candidates(pool, arch)! {
			name := os.file_name(c.path)
			if c !in candidates[name] { candidates[name] << c }
		}
	}
	mut overrides := map[string]string{}
	for path in a.options['extra-recipe'] { overrides[os.file_name(os.dir(path))] = path }
	os.mkdir(a.pos[3])!
	mut details := strings.new_builder(4096)
	details.write_string('package\tarchive\tsha256\tresult\n')
	mut results := map[string]Resolution{}
	for row in packages {
		name, version, source := row['package'], row['version'], row['source_recipe']
		recipe := overrides[source] or { os.join_path(a.pos[2], source, 'PKGBUILD.vile') }
		if !os.is_file(recipe) {
			results[name] = Resolution{ state: 'missing-recipe' }
			continue
		}
		recipe_hash := portlib.sha(recipe)!
		mut valid := map[string]string{}
		mut rejected := map[string]bool{}
		for machine in [arch, 'any'] {
			mut variants := candidates['${name}-${version}-${machine}.pkg.tar.zst'].clone()
			variants.sort_with_compare(fn (x &Candidate, y &Candidate) int {
				left := x.path + '\x00' + x.checksum
				right := y.path + '\x00' + y.checksum
				return compare_strings(&left, &right)
			})
			for c in variants {
				state := verify(c, name, version, arch, recipe_hash)
				details.write_string(portlib.tsv_row([name, c.path, c.checksum, state]))
				if state == 'verified' {
					if c.checksum !in valid { valid[c.checksum] = c.path }
				} else {
					rejected[state] = true
				}
			}
		}
		results[name] = if valid.len == 1 {
			checksum := valid.keys()[0]
			Resolution{'verified', valid[checksum], checksum, recipe_hash}
		} else {
			Resolution{
				state:      if valid.len > 0 {
					'archive-conflict'
				} else if rejected.len > 0 {
					portlib.keys(rejected).join(',')
				} else {
					'missing-receipt'
				}
				recipe_sha: recipe_hash
			}
		}
	}
	portlib.write_new(os.join_path(a.pos[3], 'candidates.tsv'), details.str())!
	mut coverage := strings.new_builder(4096)
	coverage.write_string('stage\tpackage\tversion\tsource_recipe\tstatus\tarchive\tarchive_sha256\trecipe_sha256\tprerequisites_without_verified_archive\n')
	mut counts := map[string]int{}
	for row in packages {
		name := row['package']
		result := results[name]
		counts[result.state]++
		pending := row['depends_on'].split(',').filter(it != '' && results[it].state != 'verified')
		coverage.write_string(portlib.tsv_row([row['stage'], name, row['version'],
			row['source_recipe'], result.state, result.archive, result.archive_sha, result.recipe_sha,
			pending.join(',')]))
	}
	portlib.write_new(os.join_path(a.pos[3], 'coverage.tsv'), coverage.str())!
	println([arch, ...portlib.keys(counts).map('${it}=${counts[it]}')].join(' '))
	portlib.require(packages.len > 0 && counts['verified'] == packages.len, 'archive coverage is incomplete')!
}

fn main() {
	scan() or {
		eprintln(err)
		exit(1)
	}
}
