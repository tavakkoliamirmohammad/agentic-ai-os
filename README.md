# Agentic AI OS

A throwaway AI desktop for the NVIDIA DGX Spark. One person at a time sits down and gets a full desktop with
AI coding tools, local models and the whole GPU. When they log out, everything they did is erased.

![The desktop with its welcome page](docs/welcome.jpg)

It is not an operating system of its own: the desktop is a Docker container (Ubuntu and Xfce on top of the
[vLLM](https://github.com/vllm-project/vllm) image) that opens by itself on the Spark's monitor.

**What is on it**

- **Coding assistants:** OpenCode, Claude Code, Codex, Gemini CLI
- **Local models:** Ollama and vLLM. The models stay on the Spark and are shared read-only.
- **Editors:** VS Code, Cursor (now Grok Build), JupyterLab
- **Web and tools:** Chrome, Node.js, Playwright, GitHub CLI, Vercel, Netlify, Cloudflare, Supabase

People have `sudo` inside the desktop and can install anything. A firewall keeps them away from the Spark itself
and from your local network.

## Install it on your own Spark

### What you need

- A DGX Spark, or another machine with the same GB10 chip, with its normal system (DGX OS): Docker and the GDM
  login screen are already there.
- An account on it with `sudo`, and internet. A network cable is better than Wi-Fi: the first run downloads about 140 GB.
- Up to 190 GB of free disk space. Most of it is for the local models, and you can choose fewer.

### What it changes

It is made for a machine that you want to share. Do not run it on a Spark that you use as your own desktop.

- It installs all system, driver and firmware updates.
- It adds a `kiosk` account that logs in by itself, and replaces the login screen.
- It adds firewall rules that keep the desktop away from the Spark and from your local network.

Your own account and files stay. Afterwards you manage the Spark over SSH, or with Ctrl+Alt+F3 at its keyboard.
`--undo` puts the normal login screen back.

### Steps

1. On the Spark, turn SSH on and download this repository:

       sudo apt update && sudo apt install -y git openssh-server
       sudo systemctl enable --now ssh
       git clone https://github.com/tavakkoliamirmohammad/agentic-ai-os.git
       cd agentic-ai-os

2. Make it yours:

   | Change | In this file |
   |---|---|
   | The time zone. It is set to Utah | `settings.sh` |
   | The apps you want | `settings.sh` |
   | The Ollama models, 127 GB together. Delete the lines you do not want | `models/ollama.list` |
   | The title "Welcome to Lassonde AI Lab" | `image/desktop/welcome.py` |

3. Start it, and keep the Spark plugged in:

       sudo bash setup.sh

   It shows 9 stages. It runs in the background, so a lost connection does not stop it: run the same command again to
   see how far it is.

4. If it says that the updates need a restart, run `sudo reboot`, and then step 3 again. After a firmware update the
   screen can stay black for some minutes. Do not cut the power.
5. When it says `Done`, run `sudo reboot` once more. The monitor now opens the desktop by itself, and a new, empty
   one after every **Log Out**.

### Later

| To do this | Run this |
|---|---|
| Update everything. People get the new desktop only if all tests pass | `sudo bash setup.sh` |
| Build and check a new desktop without switching to it | `sudo bash setup.sh --try` |
| Go back to the previous desktop | `sudo bash setup.sh --back` |
| Stop a setup that is running | `sudo bash setup.sh --stop` |
| Put the normal login screen back | `sudo bash setup.sh --undo`, then `sudo reboot` |

The other options, such as a folder that survives logout, are at the top of `setup.sh`.

### If something goes wrong

- The setup stops at the first problem and says why. After fixing it, run the same command again: it keeps
  what was finished.
- The full log is `/var/log/spark-sandbox-setup.log`, and each app has its own in `/var/lib/spark-sandbox/build/`.
- If the monitor stays empty, press Ctrl+Alt+F3, log in with your own account, and use `--back` or `--undo`.

### Good to know

A container is not as strict as a virtual machine, because it shares the Spark's kernel. Do not keep secrets on a
Spark that strangers use.

It was developed and tested on one Dell Pro Max with GB10. It has not been tried on a brand-new Spark from start to
finish, or on several Sparks at once. If something does not work on yours, please open an issue.

## Set up many Sparks

You need [Ansible](https://docs.ansible.com) on one computer, which can be a Spark, and SSH access to each Spark.

1. Copy `fleet/hosts.example.ini` to `fleet/hosts.ini` and fill in your Sparks.
2. Run this, and type the password of the Sparks once (it has to be the same on all of them):

       cd fleet
       ansible-playbook -K update.yml

The first Spark builds the desktop and tests it. If that fails, nothing happens on the others. If it
works, all others copy it at the same time, and each one tests it again before switching.
People who are logged in are not disturbed: the new version starts at the next login.

| To do this | Run this in `fleet` |
|---|---|
| Allow restarts (for new drivers), when nobody is using the Sparks | `ansible-playbook -K update.yml -e restart=yes` |
| Add one new Spark | add it to `hosts.ini`, then `ansible-playbook -K update.yml --limit builder,spark4` |
| Go back to the previous desktop | `ansible-playbook -K back.yml` |

## Add software

1. Make a file in `apps/`, for example `apps/vercel.sh`:

       NEEDS="node"
       newest() { npm_newest vercel; }
       add()    { npm install -g "vercel@$VERSION"; }
       check()  { vercel --version; }

   `newest` prints the newest version, `add` installs it the normal way (as root), and `check` shows
   that it starts. `apps/lib.sh` has short helpers for npm, GitHub, apt and .deb files.
   Two lines are optional: `NEEDS="node"` if it needs another app first, and `BUTTON="..."` for a
   button on the welcome page. See `apps/codex.sh`.
2. Add its name to `APPS` in `settings.sh`.
3. Try it without changing what people get: `sudo bash setup.sh --try`

Each app is a separate piece with its own version, so only what changed is installed again. A new vLLM version is the
only thing that installs all apps again. Apps with their own window are pinned to the bottom bar automatically.

Apps are kept apart: if one needs more Ubuntu packages, they are added to the base for it, and two apps cannot bring the
same file. If an app does not install or does not start, its last version that worked is used, or it is left out, and
you get a warning. The exact rules are at the top of `build.sh`.

For a program that comes with Ubuntu, such as `htop`, you do not need a file: add its name to
`image/packages`.

## Files

| | |
|---|---|
| `settings.sh` | vLLM version, time zone and the list of apps |
| `apps/` | one file per app |
| `models/` | the vLLM and Ollama models every Spark should have |
| `image/` | the desktop itself: base system, look and welcome page (its title is in `image/desktop/welcome.py`) |
| `host/` | what runs on the Spark outside the desktop: login, firewall, sharing |
| `setup.sh` | sets up one Spark; the only script you run |
| `build.sh`, `common.sh` | parts of `setup.sh` |
| `fleet/` | updates many Sparks at once |

Never put passwords, keys or `hosts.ini` in this repository. `.gitignore` already leaves them out.
