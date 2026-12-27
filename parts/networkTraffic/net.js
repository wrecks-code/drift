.pragma library
.import "../../kit/bar/units.js" as Units

// drift · Network Traffic's numbers; totals and rates are kit/services/traffic.js.

// A big download sends ~2% back as TCP ACKs (0.7 MB/s at 40 MB/s); that alone isn't an upload.
function uploadAbove(up, down, threshold) {
    return up >= threshold && up >= down * 0.05;
}

// Mbit/s → the bar's number in the chosen unit: one decimal below 10.
function fmt(mbit, inBytes) {
    return Units.number(mbit, inBytes);
}

// nethogs' KB/s → Mbit/s.
function kbToMbit(kb) {
    return kb * 1024 * 8 / 1e6;
}
