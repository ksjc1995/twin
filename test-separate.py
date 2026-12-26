"""The checks of test-separate.sh. Usage: test-separate.py <Twin> <artifact folder> <app>…"""
import json
import os
import shutil
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

TWIN, OUT, *APPS = sys.argv[1:]
HOME = os.path.expanduser('~')
TEST_HOME = HOME + '/.twin-test'  # short: a socket path has at most 103 characters
OPEN_SECONDS = 20
USER_FOLDERS = ('Desktop', 'Documents', 'Downloads', 'Movies', 'Music', 'Pictures')
SHELL_SETUP = ('.ssh', '.gitconfig', '.zshenv', '.zprofile', '.zshrc', '.bash_profile', '.bashrc', '.profile', '.nvm',
               '.config/git', '.local/bin', '.volta', '.bun', '.pyenv', '.rbenv', '.asdf', '.cargo', '.rustup')
# macOS opens these itself, for every app.
SYSTEM = ('Library/Fonts', 'Library/Keychains', 'Library/Preferences', 'Library/Caches/com.apple', 'Library/Input Methods',
          'Library/Keyboard', 'Library/Group Containers', 'Library/Containers', 'Library/ColorSync', 'Library/Spelling')
# Shared on purpose: no account and no documents in them.
SHARED = ('.vscode/extensions', '.vscode/argv.json',  # VS Code: installed extensions, start options
          '.claude/settings.json',                    # VS Code reads the user's Claude Code setup
          '.obsidian-cli.sock',                       # Obsidian: the line to its command line tool
          'Library/Caches/Mozilla/updates',           # Firefox: updates of the one installed app
          'Library/Logs/com.openai.codex', 'Library/Logs/Claude')  # ChatGPT, Claude: log lines


def run(*command, **options):
    return subprocess.run(command, capture_output=True, text=True, errors='replace', **options)


def processes():
    """pid → (parent, command line followed by its environment)."""
    found = {}
    for line in run('ps', '-axwwE', '-o', 'pid=,ppid=,command=').stdout.splitlines():
        pid, parent, command = line.split(None, 2) if len(line.split(None, 2)) == 3 else (0, 0, '')
        found[int(pid)] = (int(parent), command)
    return found


def of_copy(data):
    """Processes that name the copy's folder, and their children."""
    everything = processes()
    mine = {pid for pid, (_, command) in everything.items() if data + '/' in command and pid != os.getpid()}
    while True:
        more = {pid for pid, (parent, _) in everything.items() if parent in mine} - mine
        if not more:
            return {pid: everything[pid][1] for pid in mine}
        mine |= more


def normal_pids(executable):
    return {pid for pid, (_, command) in processes().items()
            if (command + ' ').startswith(executable + ' ') and '/Twin Clones/' not in command}


def user_data(pids, app):
    """Files in the user's home that the copy has open, without the user's own folders and macOS's files."""
    found = set()
    for line in run('lsof', '-nP', '-Fn', '-p', ','.join(map(str, pids))).stdout.splitlines():
        path = line[1:]
        if not path.startswith(HOME + '/') or path.startswith((TEST_HOME, app)):
            continue
        inside = path[len(HOME) + 1:]
        if inside.startswith(('Library/', '.')) and not inside.startswith(SYSTEM + SHELL_SETUP + SHARED):
            found.add('/'.join(inside.split('/')[:3]))
    return sorted(found)


def picture(pids, file):
    script = '''import CoreGraphics
let pids = Set(CommandLine.arguments.dropFirst().compactMap { Int($0) })
let all = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
func area(_ w: [String: Any]) -> Double { let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]; return (b["Width"] ?? 0) * (b["Height"] ?? 0) }
let mine = all.filter { pids.contains($0["kCGWindowOwnerPID"] as? Int ?? 0) && ($0["kCGWindowLayer"] as? Int) == 0 && area($0) > 20000 }
if let best = mine.max(by: { area($0) < area($1) }) { print(best["kCGWindowNumber"]!) }'''
    window = run('swift', '-', *map(str, pids), input=script).stdout.strip()
    return bool(window) and run('screencapture', '-x', '-o', '-l' + window, file).returncode == 0


def check(argument):
    refused, app = argument.startswith('!'), argument.lstrip('!').rstrip('/')
    name = os.path.basename(app)[:-len('.app')]
    checks = []

    def record(title, passed, detail=''):
        checks.append({'app': name, 'check': title, 'pass': bool(passed), 'detail': str(detail)})

    made = run(TWIN, '--make-copy', app, env={**os.environ, 'CFFIXED_USER_HOME': TEST_HOME})
    message = (made.stdout + made.stderr).strip()
    if refused:
        record('Twin refuses to copy', made.returncode != 0, message)
        return checks
    record('Twin makes the copy', made.returncode == 0, message)
    if made.returncode:
        return checks
    launcher = next(line for line in message.splitlines() if line.startswith('Launcher: '))[len('Launcher: '):]
    data = f'{TEST_HOME}/Library/Application Support/Twin Clones/{os.path.basename(launcher)[:-len(".app")]}'
    script = open(launcher + '/Contents/MacOS/launch').read()
    executable = script.split("EXECUTABLE='", 1)[1].split("'\n", 1)[0]
    normal_before = normal_pids(executable)

    run('open', '-g', launcher)
    time.sleep(OPEN_SECONDS)
    running = of_copy(data)
    record('copy stays open', any(command.startswith(executable) for command in running.values()), f'{len(running)} processes')
    record('normal app does not start', normal_pids(executable) <= normal_before, normal_pids(executable) - normal_before or '')
    record('uses no app data of the user', not (shared := user_data(running, app)), ', '.join(shared))
    own = sum(len(files) for _, _, files in os.walk(data))
    record('copy writes to its own folder', own > 0, f'{own} files')
    home = data + '/home'
    if os.path.isdir(home + '/Library'):
        wrong = [f for f in USER_FOLDERS if os.path.realpath(f'{home}/{f}') != os.path.realpath(f'{HOME}/{f}')]
        record("Documents and Downloads are the user's", not wrong, ', '.join(wrong))
    if ' HOME="$DATA/home"' in script:
        record('has no Keychain', not os.path.lexists(home + '/Library/Keychains'))
        lost = [f for f in SHELL_SETUP if os.path.exists(f'{HOME}/{f}') and os.path.realpath(f'{home}/{f}') != os.path.realpath(f'{HOME}/{f}')]
        record('keeps the shell, git and SSH setup', not lost, ', '.join(lost))
    record('window picture', picture(running, f'{OUT}/{name}.png'), f'{OUT}/{name}.png')

    for ask in (signal.SIGTERM, signal.SIGKILL):
        for pid in of_copy(data):
            try:
                os.kill(pid, ask)
            except ProcessLookupError:
                pass
        time.sleep(3)
    return checks


def deleting_keeps_user_files():
    """A copy's folder has links to the user's folders. Its deletion must remove the links only."""
    kept = {f: sorted(os.listdir(f'{HOME}/{f}')) for f in ('Movies', 'Music', 'Pictures') if os.access(f'{HOME}/{f}', os.R_OK)}
    shutil.rmtree(TEST_HOME, ignore_errors=True)
    now = {f: sorted(os.listdir(f'{HOME}/{f}')) for f in kept}
    return {'app': '', 'check': "deleting the copy keeps the user's files", 'pass': kept == now and not os.path.exists(TEST_HOME),
            'detail': ', '.join(kept)}


shutil.rmtree(TEST_HOME, ignore_errors=True)
os.makedirs(TEST_HOME)
with ThreadPoolExecutor(6) as pool:
    results = [item for checks in pool.map(check, APPS) for item in checks]
results.append(deleting_keeps_user_files())
passed = all(item['pass'] for item in results)
json.dump({'pass': passed, 'checks': results}, open(OUT + '/report.json', 'w'), indent=1)
for item in results:
    print('ok  ' if item['pass'] else 'FAIL', item['app'], '|', item['check'], '|', item['detail'][:230].replace('\n', ' '))
print('SEPARATE TEST', 'PASS' if passed else 'FAIL')
sys.exit(0 if passed else 1)
