module main

import os
import strings
import veb

struct Feed {
	root string
	urls map[string]string
	page string
}

struct Context {
	veb.Context
}

fn new_feed(root string, packages []Package) !&Feed {
	mut urls := map[string]string{}
	for arch in architectures {
		for name in index_files {
			if !os.is_file(os.join_path(root, arch, name)) {
				return error('missing ${arch}/${name}')
			}
		}
		for pkg in packages {
			if pkg.arch == arch || pkg.arch == 'any' {
				urls['${arch}/${pkg.filename}'] = pkg.url
				urls['${arch}/${pkg.filename}.sig'] = pkg.signature
			}
		}
	}
	return &Feed{ root: root, urls: urls, page: package_page(packages) }
}

fn escape(text string) string {
	return text.replace_each(['&', '&amp;', '<', '&lt;', '>', '&gt;', '"', '&quot;', "'", '&#39;'])
}

fn package_page(packages []Package) string {
	mut html := strings.new_builder(4096)
	html.writeln('<!doctype html><html lang="en"><meta charset="utf-8"><title>Vinix Ports</title>')
	html.writeln('<h1>Vinix Ports</h1>')
	html.writeln('<p>Repository indexes: <a href="/x86_64/vinix.db">x86_64</a>, <a href="/aarch64/vinix.db">AArch64</a></p>')
	html.writeln('<table><thead><tr><th>Package</th><th>Version</th><th>Architecture</th><th>Description</th><th>Download</th></tr></thead><tbody>')
	for pkg in packages {
		arch := if pkg.arch == 'any' { 'x86_64' } else { pkg.arch }
		href := escape('/${arch}/${pkg.filename}')
		html.writeln('<tr><td>${escape(pkg.name)}</td><td>${escape(pkg.version)}</td>' +
			'<td>${escape(pkg.arch)}</td><td>${escape(pkg.description)}</td>' +
			'<td><a href="${href}">Package</a> <a href="${href}.sig">Signature</a></td></tr>')
	}
	html.writeln('</tbody></table></html>')
	return html.str()
}

@['/'; get]
pub fn (app &Feed) index(mut ctx Context) veb.Result {
	return ctx.html(app.page)
}

@['/:arch/:name'; get]
pub fn (app &Feed) asset(mut ctx Context, arch string, name string) veb.Result {
	if arch !in architectures {
		return ctx.not_found()
	}
	if name in index_files {
		return ctx.file(os.join_path(app.root, arch, name))
	}
	url := app.urls['${arch}/${name}'] or { return ctx.not_found() }
	return ctx.redirect(url, typ: .found)
}
