module portlib

import crypto.sha256
import encoding.csv
import os
import strconv
import strings

pub const root = @VMODROOT

pub struct Args {
pub:
	pos     []string
	options map[string][]string
}

pub fn (a Args) has(name string) bool {
	return name in a.options
}

pub fn (a Args) value(name string) string {
	values := a.options[name]
	return if values.len == 0 { '' } else { values.last() }
}

pub fn args(argv []string, usages string, min int, max int, switches []string, valued []string) !Args {
	if argv in [['-h'], ['--help']] {
		println('Usage: ${usages}')
		exit(0)
	}
	mut options := map[string][]string{}
	mut pos := []string{}
	mut literal := false
	mut i := 0
	for i < argv.len {
		argument := argv[i]
		i++
		if !literal && argument == '--' {
			literal = true
		} else if !literal && argument.starts_with('--') {
			name, inline := argument[2..].split_once('=') or { argument[2..], '' }
			if name in switches && inline == '' && !argument.contains('=') {
				options[name] = ['true']
			} else if name in valued {
				mut value := inline
				if !argument.contains('=') {
					if i == argv.len || argv[i].starts_with('--') {
						return error('missing value for --${name}')
					}
					value = argv[i]
					i++
				}
				options[name] << value
			} else {
				return error('unknown option ${argument}')
			}
		} else {
			pos << argument
		}
	}
	if pos.len < min || (max >= 0 && pos.len > max) {
		return error('usage: ${usages}')
	}
	return Args{pos, options}
}

pub fn require(condition bool, message string) ! {
	if !condition { return error(message) }
}

pub fn keys[T](table map[string]T) []string {
	mut names := table.keys()
	names.sort()
	return names
}

pub fn architecture(arch string) !string {
	require(arch in ['x86_64', 'aarch64'], 'unsupported architecture: ${arch}')!
	return arch
}

pub fn env_args(changes map[string]string) []string {
	mut argv := ['env']
	for name, value in changes {
		argv << '${name}=${value}'
	}
	return argv
}

pub fn command(argv []string) !string {
	result := os.exec(argv)
	if result.exit_code != 0 {
		return error('${argv.join(' ')} failed (${result.exit_code})\n${result.output.trim_right('\n')}')
	}
	return result.output
}

pub fn run(argv []string) ! {
	print(command(argv)!)
}

pub fn logged(path string, argv []string) ! {
	require(!exists(path), 'output already exists: ${path}')!
	result := run_log(path, argv)
	require(result == 0, '${argv[0]} failed (${result}); see ${path}')!
}

pub fn tool(relative string) []string {
	return [@VEXE, 'run', os.join_path(root, relative)]
}

pub fn tmp(prefix string) !string {
	return command(['mktemp', '-d', os.join_path(os.temp_dir(), prefix + '.XXXXXX')])!.trim_space()
}

pub fn write_new(path string, content string) ! {
	mut file := os.open_file(path, 'wx') or { return error('cannot create ${path}: ${err}') }
	defer { file.close() }
	file.write_string(content)!
}

pub fn sha(path string) !string {
	mut f := os.open(path)!
	defer { f.close() }
	mut d := sha256.new()
	mut block := []u8{len: 128 * 1024}
	for {
		n := f.read(mut block) or {
			if err is os.Eof { break }
			return err
		}
		d.write(block[..n])!
	}
	return d.sum([]u8{}).hex()
}

pub fn receipt(paths []string, base string) !string {
	mut output := strings.new_builder(4096)
	for name in paths {
		path := os.join_path(base, name)
		output.write_string('${sha(path)!}  ${name}\n')
	}
	return output.str()
}

pub fn digest_ok(value string) bool {
	return value.len == 64 && value.bytes().all((it >= 48 && it <= 57) || (it >= 97 && it <= 102))
}

pub fn basename_ok(value string) bool {
	return value !in ['', '.', '..'] && !value.contains('/') && !value.contains('\\')
}

pub fn tsv_row(fields []string) string {
	return fields.map(if it.contains_any('\t\r\n"') {
		'"' + it.replace('"', '""') + '"'
	} else {
		it
	}).join('\t') + '\n'
}

pub fn tsv(path string) ![]map[string]string {
	body := os.read_file(path)!
	mut reader := csv.new_reader(body, delimiter: 9, comment: 0)
	columns := reader.read()!
	mut records := []map[string]string{}
	for {
		row := reader.read() or {
			if err.msg() == 'encoding.csv: end of file' { break }
			return error('${path}: ${err.msg()}')
		}
		require(row.len == columns.len, '${path}: wrong number of columns on row ${records.len + 2}')!
		mut record := map[string]string{}
		for i, column in columns {
			record[column] = row[i]
		}
		records << record
	}
	return records
}

pub fn named(rows []map[string]string, column string) !map[string]map[string]string {
	mut indexed := map[string]map[string]string{}
	for row in rows {
		name := row[column] or { return error('missing column ${column}') }
		require(name !in indexed && name != '', 'duplicate or empty record: ${name}')!
		indexed[name] = row.clone()
	}
	return indexed
}

pub fn desc(data string) map[string]string {
	mut result := map[string]string{}
	for block in data.trim_space().split('\n\n') {
		name, value := block.split_once('\n') or { continue }
		if name.len > 2 && name.starts_with('%') && name.ends_with('%') {
			result[name[1..name.len - 1]] = value
		}
	}
	return result
}

pub fn metadata(data string) map[string][]string {
	mut values := map[string][]string{}
	for line in data.split_into_lines() {
		key, value := line.split_once(' = ') or { continue }
		values[key] << value
	}
	return values
}

pub fn version_compare(a string, b string) !int {
	return strconv.atoi(command(['vercmp', a, b])!.trim_space())
}

pub fn mode(path string) !int {
	info := os.lstat(path)!
	return int(info.mode) & 0o7777
}

pub fn real(path string) !string {
	p := os.real_path(path)
	require(os.exists(p), 'missing path: ${path}')!
	return p
}

// Resolve existing ancestors before comparing a planned output with its inputs.
pub fn output_path(path string) string {
	full := if os.is_abs_path(path) { path } else { os.join_path(os.getwd(), path) }
	if os.exists(full) { return os.real_path(full) }
	parent := os.dir(full)
	if parent == full { return full }
	return os.norm_path(os.join_path(output_path(parent), os.base(full)))
}

pub fn within(path string, directory string) bool {
	return path == directory || path.starts_with(directory.trim_right('/') + '/')
}

pub fn resolve_from(base string, path string) string {
	return if os.is_abs_path(path) { path } else { os.join_path(base, path) }
}

pub fn grouped(argv []string, names []string, width int) ![]string {
	mut result := []string{}
	mut index := 0
	for index < argv.len {
		arg := argv[index]
		index++
		if arg.starts_with('--') && arg[2..] in names {
			require(index + width <= argv.len && !argv[index..index + width].any(it.starts_with('--')), '${arg} requires ${width} values')!
			result << arg + '=' + argv[index..index + width].join('\x00')
			index += width
		} else {
			result << arg
		}
	}
	return result
}
