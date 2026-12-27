// Unit tests for surfaces/greeter/greeter.js: who can log in, the sessions, a desktop
// file's Exec as words, the failure text. Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
vm.runInNewContext(readFileSync(new URL("../../surfaces/greeter/greeter.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "")
    + "\nthis.G = { users, shown, sessions, argv, environment, pick, next, state, failure, POWER };", ctx);
const G = ctx.G;
const plain = v => JSON.parse(JSON.stringify(v));

test("people: uid 1000 and up with a login shell, by uid", () => {
    const passwd = ["root:x:0:0:root:/root:/bin/bash", "greeter:x:964:964::/var/lib/greetd:/bin/false",
                    "ben:x:1001:1001::/home/ben:/bin/bash", "anna:x:1000:1000:Anna Berg,,,:/home/anna:/usr/bin/fish",
                    "nobody:x:65534:65534:Nobody:/:/usr/bin/nologin", "svc:x:1002:1002::/srv:/usr/sbin/nologin", "broken line"].join("\n");
    assert.deepEqual(plain(G.users(passwd)), [{ name: "anna", full: "Anna Berg", uid: 1000 }, { name: "ben", full: "", uid: 1001 }]);
    assert.equal(G.shown({ name: "ben", full: "" }), "ben");
    assert.equal(G.shown({ name: "anna", full: "Anna Berg" }), "Anna Berg");
    assert.equal(G.users("").length, 0);
});

test("sessions: Drift's first, the first folder wins, hidden ones left out", () => {
    const listing = ["@@/usr/share/wayland-sessions/hyprland.desktop", "[Desktop Entry]", "Name=Hyprland", "Exec=start-hyprland", "DesktopNames=Hyprland",
                     "@@/usr/local/share/wayland-sessions/hyprland-drift.desktop", "[Desktop Entry]", "Name=Hyprland (Drift)", "Exec=start-hyprland-drift",
                     "[Desktop Action x]", "Name=Not this", "@@/usr/share/wayland-sessions/hyprland-drift.desktop", "[Desktop Entry]", "Name=Second copy", "Exec=x",
                     "@@/usr/share/wayland-sessions/hidden.desktop", "[Desktop Entry]", "Name=Hidden", "Exec=h", "NoDisplay=true"].join("\n");
    const s = plain(G.sessions(listing));
    assert.deepEqual(s.map(x => x.name), ["Hyprland (Drift)", "Hyprland"]);
    assert.equal(s[1].desktop, "Hyprland");
    assert.equal(s[0].desktop, "hyprland-drift", "no DesktopNames: the file's name");
});

test("Exec as words: quotes kept together, field codes dropped", () => {
    assert.deepEqual(plain(G.argv('env A=1 "my session" --x %U')), ["env", "A=1", "my session", "--x"]);
    assert.deepEqual(plain(G.argv("")), []);
    assert.deepEqual(plain(G.environment({ desktop: "Hyprland" })), ["XDG_SESSION_TYPE=wayland", "XDG_SESSION_DESKTOP=Hyprland"]);
});

test("the remembered one is picked while it is there", () => {
    const list = [{ name: "anna" }, { name: "ben" }];
    assert.equal(G.pick(list, "name", "ben"), 1);
    assert.equal(G.pick(list, "name", "gone"), 0);
    assert.equal(G.next(1, 2), 0);
    assert.deepEqual(plain(G.state("not json")), {});
    assert.equal(G.state('{"user":"ben"}').user, "ben");
});

test("a failed login: PAM's texts are a wrong password, greetd's others are shown as they are", () => {
    assert.equal(G.failure("pam_authenticate: AUTH_ERR"), "Wrong password");
    assert.equal(G.failure("Authentication failure"), "Wrong password");
    assert.equal(G.failure(""), "Wrong password");
    assert.equal(G.failure("account expired"), "account expired");
    assert.deepEqual(plain(G.POWER.map(p => p.id)), ["suspend", "reboot", "poweroff"]);
});
