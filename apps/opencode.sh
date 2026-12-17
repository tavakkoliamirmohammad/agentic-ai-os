# OpenCode, exactly as it ships.
BUTTON="Coding assistants | OpenCode | Free cloud models, no account needed | opencode"
newest() { get -m 30 https://opencode.ai/update/api/latest/cli/npm | json version; }
add()    { as_guest "curl -fsSL https://opencode.ai/v2/install | VERSION=$VERSION bash"; }
check()  { opencode --version; }
