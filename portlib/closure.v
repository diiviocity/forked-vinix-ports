module portlib

import os

pub fn runtime_packages(plan string, coverage string, roots []string) !map[string]map[string]string {
	packages := named(tsv(coverage)!, 'package')!
	mut edges := map[string][]string{}
	for row in tsv(os.join_path(plan, 'edges.tsv'))! {
		if row['kind'] == 'depend' {
			edges[row['package']] << row['selected_provider']
		}
	}
	mut pending := roots.clone()
	mut selected := map[string]map[string]string{}
	for pending.len != 0 {
		name := pending.pop()
		if name in selected { continue }
		selected[name] = packages[name] or {
			return error('unknown package or unresolved runtime provider: ${name}')
		}
		pending << edges[name].filter(it !in selected)
	}
	return selected
}
