# Puts an app or a database online.
NEEDS="node"
newest() { npm_newest wrangler; }
add()    { npm install -g "wrangler@$VERSION"; }
check()  { wrangler --version; }
