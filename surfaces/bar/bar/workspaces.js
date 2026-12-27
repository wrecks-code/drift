.pragma library

// The workspaces one monitor's bar shows, from Hyprland's workspaces and monitors (HyprQuery):
// the normal ones (id > 0) on that monitor, by id, its active one marked.
function forMonitor(workspaces, monitors, name) {
    const mon = (monitors ?? []).find(m => m.name === name);
    const active = mon?.activeWorkspace?.id ?? -1;
    return (workspaces ?? []).filter(w => w.monitor === name && w.id > 0).sort((a, b) => a.id - b.id).map(w => ({
                id: w.id,
                active: w.id === active
            }));
}

// Only with more than one workspace on the monitor (a choice of taste): with one, the bar looks
// as before.
function shown(list) {
    return (list ?? []).length >= 2;
}
