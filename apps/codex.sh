NEEDS="node"
BUTTON="Coding assistants | Codex | With your ChatGPT account | codex"
newest() { npm_newest @openai/codex; }
add() {
  npm install -g "@openai/codex@$VERSION"
  # Its own sandbox cannot start inside a container. The container is the sandbox here.
  mkdir -p /etc/codex; echo 'sandbox_mode = "danger-full-access"' > /etc/codex/config.toml
}
check()  { codex --version; }
