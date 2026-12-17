BUTTON="Editors | VS Code | Code editor | code | window"
newest() { get -m 30 https://update.code.visualstudio.com/api/update/linux-deb-arm64/stable/latest | json productVersion; }
add() {
  deb_add "https://update.code.visualstudio.com/$VERSION/linux-deb-arm64/stable"
  no_sandbox /usr/share/code/code /usr/bin/code code
}
check()  { code --version; }
