module main

import json2
import net.urllib
import os
import portlib

struct ReleaseAsset {
	name                 string
	browser_download_url string
}

struct Release {
	tag_name   string
	draft      bool
	prerelease bool
	assets     []ReleaseAsset
}

fn release_token(value string) bool {
	return value != '' && value[0].is_alnum()
		&& value.bytes().all(it.is_alnum() || it in [`-`, `_`, `.`, `+`])
}

fn release_packages(row map[string]string, work string, keyring string) ![]Package {
	name, repo, tag := row['package'], row['repository'], row['tag']
	repo_name := repo.trim_string_left('vinix-ports/')
	portlib.require(release_token(name) && release_token(tag) && release_token(repo_name)
		&& repo == 'vinix-ports/' + repo_name, 'invalid release entry: ${name} ${repo} ${tag}')!
	base_url := 'https://github.com/${repo}/releases/download/${tag}/'
	endpoint := 'repos/${repo}/releases/tags/${urllib.query_escape(tag)}'
	response := if os.getenv('GH_TOKEN') == '' {
		portlib.command(['curl', '-fsS', '--proto', '=https', '--retry', '2', '--max-time', '30',
			'https://api.github.com/${endpoint}'])!
	} else {
		portlib.command(['gh', 'api', '--hostname', 'github.com', endpoint])!
	}
	release := json2.decode[Release](response)!
	portlib.require(release.tag_name == tag && !release.draft && !release.prerelease,
		'${repo}: expected published release ${tag}')!
	mut urls := map[string]string{}
	for asset in release.assets {
		portlib.require(asset.name !in urls, '${repo}: duplicate asset ${asset.name}')!
		urls[asset.name] = asset.browser_download_url
	}

	mut packages := []Package{}
	for arch in ['any', ...architectures] {
		filename := '${name}-${tag}-${arch}.pkg.tar.zst'
		url := urls[filename] or { continue }
		signature := urls[filename + '.sig'] or { return error('${filename}: missing signature') }
		portlib.require(url.starts_with('https://github.com/')
			&& signature.starts_with('https://github.com/')
			&& urllib.path_unescape(url)! == base_url + filename
			&& urllib.path_unescape(signature)! == base_url + filename + '.sig',
			'${filename}: unexpected asset URLs')!
		path := os.join_path(work, filename)
		for suffix, remote in {
			'':     url
			'.sig': signature
		} {
			portlib.run(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry',
				'2', '--max-time', '900', '--output', path + suffix, remote])!
		}
		portlib.run(['gpgv', '--keyring', keyring, path + '.sig', path])!
		meta := portlib.metadata(portlib.command(['bsdtar', '-xOf', path, '.PKGINFO'])!)
		portlib.require(meta['pkgname'] == [name] && meta['pkgver'] == [tag]
			&& meta['arch'] == [arch] && meta['pkgdesc'].len == 1, '${filename}: invalid package metadata')!
		packages << Package{name, tag, arch, meta['pkgdesc'][0], filename, url, signature}
	}
	found := packages.map(it.arch)
	portlib.require(found == ['any'] || found == architectures,
		'${repo} ${tag}: expected one any package or both native packages')!
	return packages
}

fn build(index string, certificate string, signer string, output string) ! {
	destination := os.abs_path(output)
	portlib.require(!os.exists(destination) && !os.is_link(destination), 'feed already exists: ${destination}')!
	portlib.require(signer != '' && !signer.starts_with('-'), 'set the index signing key fingerprint')!
	rows := portlib.tsv(index)!
	portlib.require(rows.len > 0, 'package index is empty')!
	// Stage on the destination filesystem so only a complete snapshot becomes visible.
	stage := portlib.command(['mktemp', '-d', destination + '.XXXXXX'])!.trim_space()
	defer { os.rmdir_all(stage) or {} }
	work := portlib.tmp('vinix-ports-index')!
	defer { os.rmdir_all(work) or {} }
	keyring := os.join_path(work, 'package-release.gpg')
	portlib.run(['gpg', '--batch', '--dearmor', '--output', keyring, os.abs_path(certificate)])!

	mut names := map[string]bool{}
	mut packages := []Package{}
	for row in rows {
		name := row['package']
		portlib.require(name !in names, 'duplicate package in index: ${name}')!
		names[name] = true
		packages << release_packages(row, work, keyring)!
	}
	packages.sort(a.filename < b.filename)
	mut repo_add := ['repo-add', '--nocolor', '--sign', '--key', signer]
	if portlib.command(['repo-add', '--help'])!.contains('--include-sigs') {
		repo_add << '--include-sigs'
	}
	for arch in architectures {
		dir := os.join_path(stage, arch)
		os.mkdir(dir)!
		selected := packages.filter(it.arch == arch || it.arch == 'any')
		archives := selected.map(os.join_path(work, it.filename))
		portlib.run([...repo_add, os.join_path(dir, 'vinix.db.tar.gz'), ...archives])!
		for pkg in selected {
			meta := portlib.command(['bsdtar', '-xOf', os.join_path(dir, 'vinix.db'),
				'${pkg.name}-${pkg.version}/desc'])!
			portlib.require(meta.contains('\n%PGPSIG%\n'), 'index omitted signature for ${pkg.filename}')!
		}
	}
	os.write_file(os.join_path(stage, 'packages.json'), json2.encode(packages))!
	os.chmod(stage, 0o755)!
	portlib.require(!os.exists(destination) && !os.is_link(destination), 'feed already exists: ${destination}')!
	os.rename(stage, destination)!
}
