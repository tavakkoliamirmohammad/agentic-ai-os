# In its own folder, so it cannot change vLLM's packages. Notebooks can still use them (PyTorch and so on).
BUTTON="Editors | JupyterLab | Notebooks, in the browser | jupyter lab"
newest() { get -m 30 https://pypi.org/pypi/jupyterlab/json | json info.version; }
add() {
  uv venv -q --seed --python /usr/bin/python3 /opt/jupyter
  uv pip install -q --no-cache --python /opt/jupyter/bin/python "jupyterlab==$VERSION"
  /usr/bin/python3 -c 'import importlib.util as u, os; print(os.path.dirname(os.path.dirname(u.find_spec("torch").origin)))' \
    > "$(/opt/jupyter/bin/python -c 'import sysconfig; print(sysconfig.get_path("purelib"))')/vllm.pth"
  ln -s /opt/jupyter/bin/jupyter /opt/jupyter/bin/jupyter-lab /usr/local/bin/
  chown -R guest:guest /opt/jupyter
  printf '[Desktop Entry]\nType=Application\nName=JupyterLab\nComment=Notebooks\nExec=/usr/local/bin/jupyter lab\nIcon=/opt/jupyter/share/icons/hicolor/scalable/apps/jupyterlab.svg\nTerminal=true\nCategories=Development;\n' > /usr/share/applications/jupyterlab.desktop
}
check()  { jupyter lab --version && /opt/jupyter/bin/python -c 'import ipykernel, importlib.util as u; assert u.find_spec("torch") and u.find_spec("vllm")'; }
