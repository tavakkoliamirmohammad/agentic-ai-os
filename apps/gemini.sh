NEEDS="node"
BUTTON="Coding assistants | Gemini CLI | With your Google account | gemini"
newest() { npm_newest @google/gemini-cli; }
add()    { npm install -g "@google/gemini-cli@$VERSION"; }
check()  { gemini --version; }
