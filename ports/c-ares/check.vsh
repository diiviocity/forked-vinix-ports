import os

result := os.exec(['vinix-run', '--library-path', 'src/lib/.libs', 'src/tools/.libs/ahost', '-t', 'a',
	'localhost'])
print(result.output)
if result.exit_code != 0 || !result.output.split_into_lines().any(it.ends_with('\t127.0.0.1')) {
	eprintln('c-ares did not resolve the IPv4 loopback address')
	exit(1)
}
