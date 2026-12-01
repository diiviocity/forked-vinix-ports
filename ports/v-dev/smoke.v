module main

import json2

fn main() {
	data := json2.decode[map[string]string]('{"compiler":"V"}')!
	assert data['compiler'] == 'V'
}
