# The welcome window: coding assistants, chats, editors and the models on this machine, each with a button to start it.
import glob, json, os, re, subprocess, threading, time, urllib.request
import gi
gi.require_version("Gtk", "4.0"); gi.require_version("Adw", "1")
from gi.repository import Adw, GLib, Gtk

WORK = os.path.expanduser("~/Projects")

def start(command, terminal):
    os.makedirs(WORK, exist_ok=True)
    if terminal: command = ["xfce4-terminal", "-x", "bash", "-c", 'echo "\\$ $0"; eval "$0"; exec bash', command]
    else: command = command.split()
    subprocess.Popen(command, cwd=WORK, start_new_session=True)

def row(title, about, *buttons, terminal=True):
    r = Adw.ActionRow(title=GLib.markup_escape_text(title), subtitle=GLib.markup_escape_text(about))
    for label, command in buttons:
        b = Gtk.Button(label=label, valign=Gtk.Align.CENTER, tooltip_text=command)
        b.connect("clicked", lambda _, c=command: start(c, terminal)); r.add_suffix(b)
    return r

def group(title, about, *rows):
    g = Adw.PreferencesGroup(title=title, description=about)
    for r in rows: g.add(r)
    return g

def column(*groups):
    c = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=22)
    for g in groups: c.append(g)
    return c

def apps(title, about=None):     # the buttons come from the app files, see build.sh
    rows = []
    for line in open("/usr/local/share/spark/buttons"):
        where, name, text, command, kind, _ = [part.strip() for part in line.split("|")]
        if where != title: continue
        label = "Open" if kind == "web" else "Start"
        rows.append(row(name, text, (label, "google-chrome --app=" + command if kind == "web" else command), terminal=kind == "terminal"))
    g = group(title, about, *rows); g.set_visible(bool(rows)); return g

# Both lists show what is there right now, so a new model appears by itself.
def ollama_models():
    try:
        with urllib.request.urlopen("http://127.0.0.1:11434/api/tags", timeout=3) as r: models = json.load(r)["models"]
    except Exception: return None     # Ollama is still starting
    return [(m["name"], f"{m['size'] / 1e9:.0f} GB" if m["size"] >= 1e9 else "Under 1 GB", ("Chat", f"ollama run {m['name']}"),
             ("Code", f"ollama launch opencode --model {m['name']} --yes")) for m in sorted(models, key=lambda m: m["name"])]

def vllm_models():     # every model folder in /models, with its settings file if it has one
    found = []
    for folder in sorted(os.path.dirname(f) for f in glob.glob("/models/*/config.json")):
        name = os.path.basename(folder)
        settings = [f for f in sorted(glob.glob("/models/*.yaml")) if re.search(rf"^model:\s*{re.escape(folder)}\s*$", open(f).read(), re.M)]
        command = f"vllm serve --config {settings[0]}" if settings else f"vllm serve {folder} --served-model-name {name} --host 127.0.0.1 --gpu-memory-utilization 0.7"
        found.append((name, "Starts a model server on port 8000", ("Start", command)))
    return found

class Welcome(Adw.Application):
    def do_activate(self):
        if self.get_active_window(): return self.get_active_window().present()
        Gtk.Window.set_default_icon_name("org.spark.Welcome")
        logo = Gtk.Image.new_from_file("/usr/share/icons/spark.svg"); logo.set_pixel_size(52)
        self.ollama = group("AI on this machine", "Private and free. Chat with a model, or build with it.")
        self.vllm = group("vLLM", None); self.shown = {}
        self.show(self.ollama, None); self.show(self.vllm, vllm_models())
        left = column(apps("Coding assistants", "Say what you want to build, in plain words."), apps("Chat"))
        right = column(self.ollama, self.vllm, apps("Editors"))
        columns = Gtk.Box(spacing=28, homogeneous=True, margin_top=22); columns.append(left); columns.append(right)
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6, margin_start=32, margin_end=32, margin_bottom=32)
        for w in (logo, Gtk.Label(label="Welcome to Lassonde AI Lab", css_classes=["title-1"], margin_top=6),
                  Gtk.Label(label="Everything here is installed and ready to use.", css_classes=["dim-label"]), columns): page.append(w)
        view = Adw.ToolbarView(content=Gtk.ScrolledWindow(child=page, hscrollbar_policy=Gtk.PolicyType.NEVER)); view.add_top_bar(Adw.HeaderBar(show_title=False))
        Adw.ApplicationWindow(application=self, title="Welcome", content=view, default_width=1000, default_height=880).present()
        threading.Thread(target=self.watch, daemon=True).start()
    def watch(self):
        while True:
            for g, models in (self.ollama, ollama_models()), (self.vllm, vllm_models()):
                if models is not None: GLib.idle_add(self.show, g, models)
            time.sleep(3)
    def show(self, g, models):
        old, rows = self.shown.get(g, (0, []))
        if models == old: return
        for r in rows: g.remove(r)
        rows = [row(*m) for m in models or []] or [Adw.ActionRow(title="Looking for models…" if models is None else "No models yet")]
        for r in rows: g.add(r)
        self.shown[g] = models, rows; g.set_visible(g is self.ollama or bool(models))

GLib.set_prgname("org.spark.Welcome")     # the name the glass knows this window by
Welcome(application_id="org.spark.Welcome").run()
