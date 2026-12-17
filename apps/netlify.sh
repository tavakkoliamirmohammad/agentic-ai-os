# Puts an app or a database online.
NEEDS="node"
newest() { npm_newest netlify-cli; }
add()    { npm install -g "netlify-cli@$VERSION"; }
check()  { netlify --version; }
