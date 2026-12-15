"""Connection check used by the bar. Keep startup independent of the VPN management tools."""
import json
import os
from pathlib import Path

DATA = Path(os.environ.get('XDG_DATA_HOME', Path.home() / '.local/share')) / 'hyprstack'
ROOT = Path(os.environ.get('HYPRSTACK_VPN_STATE', DATA / 'vpn'))


def proc_start(pid):
    return Path(f'/proc/{pid}/stat').read_text().rsplit(')', 1)[1].split()[19]


def read_status(root):
    try:
        session = json.loads((root / 'process.json').read_text())
    except FileNotFoundError:
        session = {}
    alive = False
    try:
        alive = proc_start(session['pid']) == session['start']
        os.kill(session['pid'], 0)
    except (OSError, KeyError):
        alive = False
    connected = alive and (session.get('mode') == 'proxy' or Path('/sys/class/net/hyprstack-vpn').exists())
    return {'connected': bool(connected), 'state': 'connected' if connected else 'disconnected',
            'reason': '', 'authUrl': '', 'server': session.get('name', '') if connected else '',
            'coreRunning': alive, 'engine': session.get('engine', '') if connected else '',
            'socksPort': session.get('socksPort', 2080), 'httpPort': session.get('httpPort', 2081)}


if __name__ == '__main__':
    print(json.dumps(read_status(ROOT), ensure_ascii=False))
