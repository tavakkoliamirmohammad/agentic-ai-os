# Google Chrome, the browser for everything. The chats are web pages that open in their own Chrome window.
# --test-type hides the warning about its sandbox (see no_sandbox), and the size keeps windows above the bottom bar.
BUTTON="Chat | ChatGPT | chatgpt.com | https://chatgpt.com | web
Chat | Claude | claude.ai | https://claude.ai | web
Chat | Gemini | gemini.google.com | https://gemini.google.com | web"
newest() { apt_newest https://dl.google.com/linux/chrome/deb/dists/stable/main/binary-arm64/Packages google-chrome-stable; }
add() {
  deb_add https://dl.google.com/linux/direct/google-chrome-stable_current_arm64.deb
  no_sandbox /usr/bin/google-chrome-stable /usr/bin/google-chrome-stable google-chrome "--no-first-run --test-type --window-size=1280,860"
}
check()  { google-chrome --version; }
