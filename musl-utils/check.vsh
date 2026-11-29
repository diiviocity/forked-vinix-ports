import os

fn run_tool(args []string) !string {
	mut cmd := ['vinix-run']
	cmd << args
	result := os.exec(cmd)
	if result.exit_code != 0 {
		return error('${args[0]}: ${result.output}')
	}
	return result.output
}

page_size := run_tool(['./getconf', 'PAGESIZE'])!.trim_space().int()
assert page_size > 0 && (page_size & (page_size - 1)) == 0
passwd := run_tool(['./getent', 'passwd', '0'])!.trim_space().split(':')
assert passwd.len >= 4 && passwd[2] == '0'
os.write_file_array('latin1.txt', [u8(0xe9)])!
assert run_tool(['./iconv', '-f', 'ISO-8859-1', '-t', 'UTF-8', 'latin1.txt'])! == 'é'
