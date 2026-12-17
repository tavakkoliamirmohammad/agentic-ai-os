# Ollama. The models stay on the machine, outside the image.
newest() { github_newest ollama/ollama; }
add()    { get https://ollama.com/install.sh | OLLAMA_VERSION=$VERSION sh; }
check()  { ollama --version; }
