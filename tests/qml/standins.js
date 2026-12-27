.pragma library

// The StandInPanel windows that exist, for a test shell to find a surface's own windows.
var windows = [];

function add(w) {
    windows.push(w);
}

function remove(w) {
    const i = windows.indexOf(w);
    if (i >= 0)
        windows.splice(i, 1);
}
