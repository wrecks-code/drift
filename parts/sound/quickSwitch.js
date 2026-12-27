.pragma library

// drift · Sound's quick switch: which output a click on the volume icon (Quick Settings) goes to,
// which microphone comes along, and which one a click on the microphone icon goes to. Plain
// names in, plain names out, so it is testable; Quick Settings' Status.qml applies the result.
//
// Settings (driftSound): outputSwitch [{ name, label, input }] in the order the user set, `input`
// the source that goes with that output ("" = the input stays as it is); inputSwitch
// [{ name, label }]. State (session.json): recentOutputs, the outputs used last, newest first
// (kit/services/Audio.qml keeps it).

// The saved list (or its JSON text, as older versions stored it); garbage and entries without a
// name are none.
function picked(saved) {
    var v = saved;
    if (typeof v === "string") {
        try {
            v = JSON.parse(v);
        } catch (e) {
            return [];
        }
    }
    return Array.isArray(v) ? v.filter(function (d) {
        return d && typeof d.name === "string" && d.name !== "";
    }) : [];
}

// The outputs a click cycles through, by name: the picked ones that are connected, in their
// order. With none picked, or none of them connected: the two outputs used last that are
// connected, topped up from the other connected outputs in their order.
function ring(pickedList, recent, live) {
    var mine = picked(pickedList).map(function (d) {
        return d.name;
    }).filter(function (n) {
        return live.indexOf(n) !== -1;
    });
    if (mine.length > 0)
        return mine;
    var pair = [];
    var add = function (n) {
        if (pair.length < 2 && live.indexOf(n) !== -1 && pair.indexOf(n) === -1)
            pair.push(n);
    };
    (Array.isArray(recent) ? recent : []).forEach(add);
    live.forEach(add);
    return pair;
}

// The name after `current` in `names` (the first when `current` is not in it); "" for none.
function after(names, current) {
    if (names.length === 0)
        return "";
    var i = names.indexOf(current);
    return names[(i + 1) % names.length];
}

// The input picked with an output, while it is connected; "" otherwise.
function pairedInput(pickedList, output, liveInputs) {
    var entry = picked(pickedList).filter(function (d) {
        return d.name === output;
    })[0];
    var input = entry && typeof entry.input === "string" ? entry.input : "";
    return input !== "" && liveInputs.indexOf(input) !== -1 ? input : "";
}

// One click on the volume icon. s: { outputs: outputSwitch, recent, sinks: connected output
// names, sources: connected input names, current: the output in use }.
// Returns { output, input }: the output to use ("" = no output at all) and the input that goes
// with it ("" = leave the input alone).
function nextOutput(s) {
    var output = after(ring(s.outputs, s.recent, s.sinks || []), s.current || "");
    return { output: output, input: output === "" ? "" : pairedInput(s.outputs, output, s.sources || []) };
}

// One click on the microphone icon: the next picked input that is connected ("" = none picked or
// none connected).
function nextInput(pickedList, liveInputs, current) {
    var mine = picked(pickedList).map(function (d) {
        return d.name;
    }).filter(function (n) {
        return liveInputs.indexOf(n) !== -1;
    });
    return after(mine, current || "");
}

// An output used just now in front of the list, each name once, at most `max` (8) kept.
function remember(recent, name, max) {
    var list = (Array.isArray(recent) ? recent : []).filter(function (n) {
        return typeof n === "string" && n !== "" && n !== name;
    });
    if (name)
        list.unshift(name);
    return list.slice(0, max || 8);
}

// Rows for the settings page's list: the picked entries first, in their order (with what is
// known now of each), then every other connected device, off. live: [{ name, label }].
function rows(pickedList, live) {
    var saved = picked(pickedList);
    var out = saved.map(function (d) {
        var now = live.filter(function (l) {
            return l.name === d.name;
        })[0];
        return { name: d.name, label: now ? now.label : (d.label || d.name), input: typeof d.input === "string" ? d.input : "", connected: !!now, on: true };
    });
    live.forEach(function (l) {
        if (!out.some(function (r) {
            return r.name === l.name;
        }))
            out.push({ name: l.name, label: l.label, input: "", connected: true, on: false });
    });
    return out;
}

// What the page stores from its rows: the ones switched on, in their order. Outputs keep their
// input (withInput), inputs don't have one.
function save(rowList, withInput) {
    return rowList.filter(function (r) {
        return r.on;
    }).map(function (r) {
        return withInput ? { name: r.name, label: r.label, input: r.input || "" } : { name: r.name, label: r.label };
    });
}
