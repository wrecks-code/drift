// Unit tests for kit/bar/drives.js: which drives drift · Disk Space knows,
// how they are named, shown and kept while unplugged. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const units = readFileSync(new URL("../../kit/bar/units.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nvar Units = { percent, bytes, short, number, rate, pending };\n";
const ctx = {};
// drives.js imports units.js (`.import`): QML resolves it, here the source comes first in one scope.
const dssrc = readFileSync(new URL("../../kit/qs/settings.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
vm.runInNewContext("var Units = (function () { " + units + " return Units; })();\nvar DS = (function () { " + dssrc + " return { list: list }; })();\n" + readFileSync(new URL("../../kit/bar/drives.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/gm, "") + "\nthis.D = { parse, merge, readConfig, toConfig, defaultShow, short, long, selectable, chosen, choose };", ctx);
const D = ctx.D;
const plain = x => JSON.parse(JSON.stringify(x));

const dev = (path, extra = {}) => ({ path, pkname: null, type: "part", rota: false, model: null, tran: null, fstype: "ext4", label: null, uuid: path.slice(5), mountpoints: [null], fssize: null, fsused: null, fsavail: null, ...extra });
const lsblk = JSON.stringify({ blockdevices: [
    dev("/dev/nvme0n1", { type: "disk", model: "Example SSD 100  ", tran: "nvme" }),
    dev("/dev/nvme0n1p1", { pkname: "nvme0n1", fstype: "vfat", mountpoints: ["/boot"], fssize: "1073741824", fsused: "100000000", fsavail: "973741824" }),
    dev("/dev/nvme0n1p2", { pkname: "nvme0n1", fstype: "btrfs", mountpoints: ["/home", "/", "/var/log"], fssize: "1000000000000", fsused: "600000000000", fsavail: "300000000000" }),
    dev("/dev/sda", { type: "disk", rota: true, model: "WDC" }),
    dev("/dev/sda1", { pkname: "sda", fstype: "ntfs", label: "hdd1", mountpoints: ["/mnt/hdd1"], fssize: "4000000000000", fsused: "1000000000000", fsavail: "3000000000000" }),
    dev("/dev/sdb1", { tran: "usb", fstype: "exfat", mountpoints: ["/run/media/stick"], fssize: "64000000000", fsused: "1", fsavail: "1" }),
    dev("/dev/loop0", { type: "loop", mountpoints: ["/snap/x"], fssize: "1000", fsused: "1000", fsavail: "0" }),
    dev("/dev/sdc1", { mountpoints: [null], fssize: "1000" })
] });

test("parse: mounted filesystems only, btrfs named after /, kind from the parent disk", () => {
    const found = plain(D.parse(lsblk));
    assert.deepEqual(found.map(d => d.mount), ["/boot", "/", "/mnt/hdd1", "/run/media/stick"]);
    const root = found.find(d => d.mount === "/");
    assert.equal(root.kind, "ssd");
    assert.equal(root.model, "Example SSD 100");
    assert.equal(root.fraction, 600 / 900);   // reserved blocks are neither used nor free, as in df
    assert.equal(found.find(d => d.mount === "/mnt/hdd1").kind, "hdd");
    assert.equal(found.find(d => d.mount === "/run/media/stick").kind, "usb");
    assert.equal(D.parse("{broken"), null);
});

test("merge: saved order first, unplugged drives kept, new ones system first and boot last", () => {
    const found = D.parse(lsblk);
    const cfg = D.readConfig(JSON.stringify([{ id: "sda1", show: "always", name: "Data" }, { id: "gone", mount: "/mnt/old", size: 5e11 }]));
    const list = plain(D.merge(found, cfg));
    assert.deepEqual(list.map(d => d.id), ["sda1", "gone", "nvme0n1p2", "sdb1", "nvme0n1p1"]);
    assert.equal(list[0].title, "Data");
    assert.equal(list[1].mounted, false);
    assert.equal(list[1].title, "old");
    assert.equal(list[2].title, "System");
    assert.equal(list[2].show, "always");
    assert.equal(list[4].show, "off");
    const again = plain(D.merge(found, D.readConfig(D.toConfig(list))));
    assert.deepEqual(again.map(d => [d.id, d.show, d.title]), list.map(d => [d.id, d.show, d.title]));
});

test("readConfig: anything unusable is an empty list", () => {
    assert.deepEqual(plain(D.readConfig("")), []);
    assert.deepEqual(plain(D.readConfig("{}")), []);
    assert.deepEqual(plain(D.readConfig("nope")), []);
    assert.deepEqual(plain(D.readConfig('[{"x":1},{"id":"a"}]')), [{ id: "a" }]);
});

test("short and long sizes in decimal units", () => {
    assert.equal(D.short(206e9), "206G");
    assert.equal(D.short(1.7e12), "1.7T");
    assert.equal(D.short(5.5e9), "5.5G");
    assert.equal(D.short(300e6), "300M");
    assert.equal(D.long(1.7e12), "1.7 TB");
    assert.equal(D.long(206e9), "206 GB");
});

test("quick settings: the system drive until picked, boot never offered, unplugged picks kept", () => {
    const found = D.parse(lsblk);
    const mounts = s => plain(D.chosen(found, s)).map(d => d.mount);
    assert.deepEqual(plain(D.selectable(found)).map(d => d.mount), ["/", "/mnt/hdd1", "/run/media/stick"]);
    assert.deepEqual(mounts(""), ["/"]);
    const two = D.choose(found, "", "sda1", true);
    assert.deepEqual(mounts(two), ["/", "/mnt/hdd1"]);
    assert.deepEqual(mounts(D.choose(found, two, "nvme0n1p2", false)), ["/mnt/hdd1"]);
    // An empty pick is the default: the system drive; no drive at all is showDrives off.
    assert.deepEqual(mounts("[]"), ["/"]);
    assert.deepEqual(plain(D.choose(found, '["gone"]', "sda1", true)), ["gone", "sda1"]);
    assert.deepEqual(plain(D.choose(found, ["gone"], "sda1", true)), ["gone", "sda1"]);
    assert.deepEqual(mounts([]), ["/"]);
});
