# Puts an app or a database online.
NEEDS="node"
newest() { npm_newest supabase; }
add()    { npm install -g "supabase@$VERSION"; }
check()  { supabase --version; }
