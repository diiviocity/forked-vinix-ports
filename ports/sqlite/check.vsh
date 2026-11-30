import os

sql := "create virtual table names using fts5(name); insert into names values('Vinix ports'); select count(*) from names where names match 'Vinix';"
result := os.exec(['vinix-run', './sqlite3', 'ports.db', sql])
assert result.exit_code == 0 && result.output.trim_space() == '1', result.output
integrity := os.exec(['vinix-run', './sqlite3', 'ports.db', 'pragma integrity_check;'])
assert integrity.exit_code == 0 && integrity.output.trim_space() == 'ok', integrity.output
shared := os.exec(['vinix-run', '--library-path', '.libs', './read-ports'])
assert shared.exit_code == 0, shared.output
