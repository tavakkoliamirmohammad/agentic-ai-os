# GitHub's command line tool.
newest() { github_newest cli/cli; }
add()    { deb_add "https://github.com/cli/cli/releases/download/v$VERSION/gh_${VERSION}_linux_arm64.deb"; }
check()  { gh --version; }
