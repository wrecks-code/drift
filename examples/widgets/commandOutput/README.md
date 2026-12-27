# Command

Runs a command now and again: the first line it prints is the pill, all of it the popout. A command that prints nothing takes the pill off the bar; one that fails shows "Failed", and the popout says why.

What to learn from it: a `Process` started by a `Timer`, its output and its exit code, and a pill that comes and goes (`DriftReveal`).

## Settings

- `command`: the line to run, by default the week of the year. Pipes and quotes work as in a terminal. It ends after 30 seconds at the latest.
- `everyMinutes`: how often it runs. The refresh button in the popout and a middle click run it at once.

An exit code other than 0 counts as failed. For a command that ends that way when it found nothing (`grep`), add `|| true`. The bar of each monitor runs the command for itself.

## Programs

`sh` and `timeout`, and what the command names.
