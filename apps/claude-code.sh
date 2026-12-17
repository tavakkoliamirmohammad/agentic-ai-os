BUTTON="Coding assistants | Claude Code | With your Claude account | claude"
newest() { get -m 30 https://downloads.claude.ai/claude-code-releases/latest; }
add()    { as_guest "curl -fsSL https://claude.ai/install.sh | bash -s $VERSION && rm -rf ~/.claude/downloads"; }
check()  { claude --version; }
