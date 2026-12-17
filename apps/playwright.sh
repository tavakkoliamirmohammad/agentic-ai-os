# Lets the coding assistants open what they built in Chrome, and try it. OpenCode is left as it ships.
NEEDS="node chrome claude-code codex gemini"
newest() { npm_newest @playwright/mcp; }
add() {
  npm install -g "@playwright/mcp@$VERSION"
  as_guest "claude mcp add -s user playwright -- playwright-mcp --browser chrome --isolated --no-sandbox
    codex mcp add playwright -- playwright-mcp --browser chrome --isolated --no-sandbox
    gemini mcp add -s user playwright playwright-mcp -- --browser chrome --isolated --no-sandbox"
}
check()  { playwright-mcp --version && grep -q playwright ~/.claude.json && grep -q playwright ~/.codex/config.toml && grep -q playwright ~/.gemini/settings.json; }
