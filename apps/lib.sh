# Short helpers for the app files.
get()           { curl -fsSL --retry 2 "$@"; }
json()          { python3 -I -c 'import json, sys; d = json.load(sys.stdin)
for k in sys.argv[1].split("."): d = d[k]
print(d)' "$1"; }
npm_newest()    { get -m 30 "https://registry.npmjs.org/$1/latest" | json version; }
github_newest() { curl -fsSLI -m 30 --retry 2 -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" | sed -n 's#.*/tag/v\{0,1\}##p'; }
apt_newest()    { get -m 60 "$1" | awk -v p="Package: $2" '/^Package: /{on = $0 == p} on && /^Version: /{print $2}' | sort -V | tail -1; }  # address of the Packages file, package
apt_add()       { apt-get install -y --no-install-recommends --no-remove "$@"; }
apt_source()    {  # name, address of its key, the rest of the line. Adds a package source, and reads only that one.
  mkdir -p /etc/apt/keyrings; get "$2" -o "/etc/apt/keyrings/$1.asc"
  echo "deb [signed-by=/etc/apt/keyrings/$1.asc] $3" > "/etc/apt/sources.list.d/$1.list"
  apt-get update -o "Dir::Etc::sourcelist=/etc/apt/sources.list.d/$1.list" -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0
}
deb_add()       { get "$1" -o /tmp/app.deb && apt_add /tmp/app.deb; }   # address of a .deb file
as_guest()      { runuser -u guest -- env HOME=/home/guest bash -c "set -e; cd; $1"; }
# Chrome and the editors have their own sandbox, which cannot start inside a container. The container is the sandbox.
no_sandbox() {  # program in the menu entry, program to run, command name, other options
  sed -i "s|Exec=$1|& --no-sandbox${4:+ $4}|" $(grep -l "Exec=$1" /usr/share/applications/*.desktop)
  printf '#!/bin/sh\nexec %s --no-sandbox %s "$@"\n' "$2" "${4:-}" > "/usr/local/bin/$3"; chmod 755 "/usr/local/bin/$3"
}
