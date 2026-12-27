"""drift · Updates for `drift apply` (bin/drift_lib/apply.py): crash-report.conf, whether `drift heal
--failed` also writes the report for a coding agent to ~/.local/state/drift/last-crash.md.
heal reads it at each failure, so nothing has to be restarted."""


FILES = ["crash-report.conf"]

LIMITS = {}


def generate(c, lua):
    return {"crash-report.conf": f"keep-last {'true' if c['crashReport'] else 'false'}\n"}
