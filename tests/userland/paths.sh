#!/bin/sh
set -eu
export PATH=/bin:/usr/bin:/sbin:/usr/sbin HOME=/tmp TERM=xterm-256color
phase=shell
finish() {
    status=$?
    if [ "$status" -ne 0 ]; then echo "VPAC package path check failed at $phase"; fi
    /sbin/poweroff -f
}
trap finish EXIT
mkdir -p /tmp
cd /tmp
/bin/zsh -fc '
    zmodload zsh/attr && zmodload zsh/zle && zmodload zsh/complete || exit 1
    autoload -Uz compinit && compinit -i -D || exit 1
    (( $+functions[_main_complete] )) || exit 1
    [[ ${_comps[pmap]} == _pmap && ${_comps[chcon]} == _selinux ]] || exit 1
    print -r -- "Zsh $ZSH_VERSION loaded modules and completions"
'
phase=terminfo
for term in linux alacritty xterm-256color; do
    infocmp "$term" >"/tmp/$term"
    grep -q "$term" "/tmp/$term"
done
phase=fonts
font=/usr/share/fonts/X11/misc/10x20.pcf.gz
index=/usr/share/fonts/X11/misc/fonts.dir
grep -q '^10x20.pcf.gz ' "$index"
family=$(fc-scan --format '%{family}' "$font")
test -n "$family"
printf 'Packaged bitmap font family: %s\n' "$family"
phase=binutils
target=$(/bin/busybox uname -m)-linux-musl
"/usr/$target/bin/as" --version
"/usr/$target/bin/ld" --verbose >/tmp/linker-script
grep -q 'SECTIONS' /tmp/linker-script
echo 'VPAC FIXTURE GUEST PASS'
