# Node.js, for web projects and for the tools below that need it. Ubuntu's own is too old.
newest() { get -m 30 https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt | sed -n 's/.*node-v\(.*\)-linux-arm64.tar.gz$/\1/p'; }
add() {
  cd /tmp; f=node-v$VERSION-linux-arm64.tar.gz
  get -O "https://nodejs.org/dist/v$VERSION/$f"
  get "https://nodejs.org/dist/v$VERSION/SHASUMS256.txt" | grep " $f\$" | sha256sum -c
  tar xzf "$f" -C /usr/local --strip-components=1 --no-same-owner
}
check() { node --version && npm --version; }
