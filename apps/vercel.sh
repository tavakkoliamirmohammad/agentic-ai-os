# Puts an app or a database online.
NEEDS="node"
newest() { npm_newest vercel; }
add()    { npm install -g "vercel@$VERSION"; }
check()  { vercel --version; }
