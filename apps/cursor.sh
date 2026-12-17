# Cursor, called Grok Build since November 2026.
BUTTON="Editors | Grok Build (was Cursor) | AI code editor, with your account | cursor | window"
CURSOR=https://api2.cursor.sh/updates/api/download/stable/linux-arm64/cursor
newest() { get -m 30 $CURSOR | json version; }
add() {
  deb_add "$(get $CURSOR | json debUrl)"
  no_sandbox /usr/share/cursor/cursor /usr/bin/grok-build cursor
}
check()  { test -x /usr/bin/grok-build && ! ldd /usr/share/cursor/cursor | grep 'not found'; }
