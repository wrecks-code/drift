# Running Tasks

Reference for `parts/runningTasks/`.

A bar widget for long jobs: builds, downloads, coding agents. Hidden with nothing going on. Else up to three numbers, each with its own icon: a speech bubble (attention tone) for what waits for you, a tick (a triangle if one failed) for what is finished, an hourglass for what runs. The popout lists them; a click goes to the task's window, and a finished task is gone after that. A middle click on the pill goes to the next one: the one waiting longest, else the latest finished. Off the bar until you put it there.

The widget knows no program. `drift-task` tells it what runs, called by you or by a program's hook. Claude Code's sessions have a reader of their own, `drift-claude-tasks`, off until its setting is on.

## Settings

The page (Running Tasks in the settings app) and its keys in `driftRunningTasks`:

| Key | What it changes |
|---|---|
| `showRunning` | the hourglass and its number; off, the pill comes only once one waits or is finished |
| `keepMinutes` | how long a finished task you never clicked stays listed; 0: until clicked (a day at most) |
| `claudeSessions` | Claude Code's sessions as tasks, read from its own session files; off by default, on the page only where `~/.claude/sessions` exists |

## Files and units

| File | What |
|---|---|
| `drift-task` | the helper (`~/.local/bin/drift-task`) |
| `drift-claude-tasks` | the reader of Claude Code's sessions; runs only with its setting on |
| `$XDG_RUNTIME_DIR/drift/task/tasks.json` | the tasks: id, title, state, since when, the program's process and its ancestors, the window. Mode 600, gone at logout, replaced in one step by one writer at a time (`lock`) |
| `$XDG_RUNTIME_DIR/drift/task/claude.json` | the same for Claude Code's sessions, written by their reader |

Titles can be private: they are in that file only, never in a log.

## Programs

```sh
drift-task run "Backup" -- restic backup ~/Documents   # its exit code, output and Ctrl+C stay the command's
drift-task start nightly --title "Nightly build"       # for a script, by an id it chooses
drift-task waiting nightly
drift-task resume nightly
drift-task done nightly                                # or: done nightly --failed
drift-task clear nightly
```

A task belongs to the program that called `drift-task` (past the `sh -c` of a hook; `--pid` names another one). When that program ends while its task runs or waits, the task goes away: `drift-task watch`, which the bar runs only while there is such a task, sleeps on the process itself. The window is the one that was focused when the task started, if it is the program's, else the one of its nearest ancestor that has a window. In tmux or over ssh no ancestor has one: such a task is listed, but a click finds no window. Several sessions in one window (tabs, a desktop app) are told apart by their titles only: a click brings up the window, not the tab.

A state call takes at most a second whatever happens, and prints nothing.

### Claude Code

Switch on Settings → Running Tasks → Claude Code sessions. Nothing is set up in Claude. The reader sleeps until a file in `~/.claude/sessions` changes or a session's process ends, and takes the session's title, status, since when, and its process from it, no other field. A busy session runs, an idle one is finished; it waits for you when the end of its transcript (the last 256 KB, read once as it turns idle and once more 2 s later) holds an open question: an AskUserQuestion without its answer, a `wrap_up` call with an `ask`, or a last text that ends with a question mark. In doubt it is finished. No text of it is kept. Sessions idle for longer than `keepMinutes` when the bar starts are left out. The profile stands in the row while sessions of two are listed.

These files are Claude Code's own and may change with any version; what the reader does not know is finished or left out, never waiting. `drift-claude-tasks count` prints how many sessions it finds in each state, only the numbers.

### Another agent's hooks

With `--stdin` the id and the title come from the JSON an agent hands to its hook (`session_id`, the folder name of `cwd`), and the exit code is always 0: `drift-task start --stdin` on a new prompt, `waiting --stdin` on a question, `resume --stdin` after the answer, `done --stdin` at the end of a turn, `clear --stdin` at the end of the session. Not in the background: two calls could then arrive in the wrong order. Claude Code's events for it ([its hooks](https://code.claude.com/docs/en/hooks)): `UserPromptSubmit`, `PermissionRequest`, `PostToolUse`, `Stop`, `SessionEnd`, for example

```json
{ "hooks": { "Stop": [{ "hooks": [{ "type": "command", "command": "drift-task done --stdin", "timeout": 5 }] }] } }
```

## Tests

`tests/unit/test_drift_task.py` runs the helper (states, exit codes, signals, a program that dies), `tests/unit/test_drift_claude_tasks.py` the reader on made-up sessions, `tests/unit/runningtasks.test.mjs` the order, the numbers and the choice of the window. `tests/showcase/make.sh --check task_focus claude_sessions` clicks tasks in a real Hyprland and looks at which window has the focus.

## Decisions

- One small file for all tasks, not one each: the bar watches files, not folders, and a lock keeps writers apart.
- No tool's event names in the code: the hook's configuration says which event means what.
- Measured (nested session, three bars, 60 s each, twice): the bar holds 3 to 5 MB more (PSS) with the widget on, its CPU stays at 0.05 to 0.2 % with and without it. `drift-task watch`, only while a task runs or waits, holds 6.4 MB and used no CPU tick. A `--stdin` call takes 16 ms (median of 60), 9 of them more than Python's own start.
