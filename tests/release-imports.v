import os
import portlib

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'release-imports.v ARCHIVE SHA256 OUTPUT SYMBOLS... [--dependencies FILE]', 4, -1, [], ['dependencies'])!
	path, checksum, out := options.pos[0], options.pos[1], options.pos[2]
	portlib.require(portlib.sha(path)! == checksum, 'release archive checksum mismatch')!
	mut counts := map[string]int{}
	for symbol in options.pos[3..] { counts[symbol] = 0 }
	work := portlib.tmp('vinix-release-imports')!
	defer { os.rmdir_all(work) or {} }
	elf := os.join_path(work, 'member')
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut results := []string{}
	mut dependencies := []string{}
	mut scanned := 0
	for {
		entry, found := archive.next()!
		if !found { break }
		if !entry.regular() { continue }
		magic := archive.read_bytes(4)!
		if !portlib.is_elf(magic) { continue }
		archive.extract(elf, magic)!
		scanned++
		report := portlib.command(['readelf', '-Wd', '--dyn-syms', elf])!
		libraries := portlib.elf_tag(report, 'NEEDED').join(',')
		member := entry.name.trim_string_left('./')
		if options.has('dependencies') { dependencies << portlib.tsv_row([member, libraries]) }
		for line in report.split_into_lines() {
			cols := line.fields()
			if !portlib.column_symbol(cols) || cols[6] != 'UND' { continue }
			name := cols[7].all_before('@')
			if name in counts {
				results << portlib.tsv_row([member, cols[7], cols[4], libraries])
				counts[name]++
			}
		}
	}
	portlib.require(scanned > 0, 'release archive contains no regular ELF files')!
	results.sort()
	portlib.write_new(out, portlib.tsv_row(['release_path', 'import', 'binding', 'needed']) + results.join(''))!
	if options.has('dependencies') {
		dependencies.sort()
		portlib.write_new(options.value('dependencies'), portlib.tsv_row([
			'release_path',
			'needed',
		]) + dependencies.join(''))!
	}
	for name in portlib.keys(counts) { println('${name}\t${counts[name]}') }
	println('Scanned ${scanned} regular ELF files')
}
