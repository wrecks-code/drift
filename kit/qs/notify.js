.pragma library

// Drift's own notifications: one app name, "Drift", so the notification list and the rules
// per app show one entry; the summary says what it is about ("Wallpaper kept", "Battery low").
// The Python side is helpers.notify_args (bin/drift_lib/helpers.py), the same shape.
//
//   Quickshell.execDetached(N.args({ icon: "dialog-error", summary: "…", body: "…" }))
//   { urgency: "low" | "normal" | "critical", actions: { default: "Open", open: "Sign in" }, timeoutMs }

var APP = "Drift";

function args(o) {
    var a = ["notify-send", "-a", APP];
    if (o.urgency)
        a.push("-u", o.urgency);
    if (o.icon)
        a.push("-i", o.icon);
    var actions = o.actions || {};
    for (var k in actions)
        a.push("-A", k + "=" + actions[k]);
    if (o.timeoutMs)
        a.push("-t", String(o.timeoutMs));
    a.push(o.summary, o.body || "");
    return a;
}
