// Unit tests for drift · Voice Call: whose faces the pill shows (voicecall.js), what DiscordCall
// reads (discordcall.js), and the plugin in Discord (discord/plugin.js) with stand-in stores.
// Run: node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const load = (path, names) => {
    const ctx = {};
    vm.runInNewContext(source(path) + `\nthis.X = { ${names} };`, ctx);
    return ctx.X;
};
const V = load("parts/voiceCall/voicecall.js", "people, faces, silence, snap");
const D = load("kit/services/discordcall.js", "read, isDiscord, NOTHING, order, afterQuiet");
const plain = v => JSON.parse(JSON.stringify(v));

const person = (id, talking = false, me = false) => ({ id, name: id, talking, me, mute: false, deaf: false, volume: 100 });
const ids = r => r.faces.map(m => m.id).join("");

test("faces: everybody, the user first, and how many are left out", () => {
    const call = { name: "", members: ["a", "b", "c", "d"].map(i => person(i)).concat([person("M", false, true)]) };
    assert.deepEqual([ids(V.faces(call, "everyone", 6)), V.faces(call, "everyone", 6).more], ["Mabcd", 0]);
    assert.deepEqual([ids(V.faces(call, "everyone", 2)), V.faces(call, "everyone", 2).more], ["Ma", 3]);
    call.members[3].talking = true;
    assert.equal(ids(V.faces(call, "everyone", 2)), "Md");
    assert.equal(ids(V.faces(null, "everyone", 6)), "");
});

test("faces: whoever talks is among them, in a silent one's place", () => {
    const call = { members: [person("a", true), person("b"), person("c"), person("d", true)] };
    assert.equal(ids(V.faces(call, "everyone", 3)), "abd");
    assert.equal(ids(V.faces(call, "talking", 3)), "ad");
    assert.equal(ids(V.faces({ members: [person("a", true), person("b", true), person("c", true)] }, "everyone", 2)), "ab");
});

test("heading, silence and the slider's hold", () => {
    assert.deepEqual([V.silence({ mute: true, deaf: true }), V.silence({ mute: true }), V.silence({})], ["deaf", "mute", ""]);
    assert.deepEqual([V.snap(96), V.snap(104.6), V.snap(80.4), V.snap(0)], [100, 100, 80, 0]);
});

test("discordcall: a broken line is nothing, clients by name", () => {
    assert.deepEqual(plain(D.read("{")), plain(D.NOTHING));
    assert.equal(D.read('{"connected": true}').connected, true);
    assert.deepEqual(["legcord", "Discord", "vesktop", "firefox", ""].map(D.isDiscord), [true, true, true, false, false]);
});

test("discordcall: an order mutes, and takes only its own mute back", () => {
    // Each story: what happens, and whether the user is muted in the end. The door orders, "dictate" is quiet.
    const muted = story => {
        const s = { call: {}, mute: false, deaf: false, quiet: false, ownMute: false, ordered: false, after: "" };
        let ours = false;
        const set = on => {
            s.mute = on;
            if (!on)
                s.ordered = false;
        };
        const obey = r => {
            Object.assign(s, { ordered: r.ordered, after: r.after });
            if (r.press)
                set(!s.mute);
        };
        const steps = {
            open: () => obey(D.order(true, s)),
            close: () => obey(D.order(false, s)),
            press: () => set(!s.mute),
            deafen: () => s.deaf = !s.deaf,
            leave: () => s.call = null,
            dictate: () => {
                s.ownMute = s.mute || s.deaf;
                s.quiet = true;
                if (ours = !s.ownMute)
                    set(true);
            },
            done: () => {
                s.quiet = false;
                if (ours && s.mute)
                    s.mute = false;
                obey(D.afterQuiet(s));
            }
        };
        story.split(" ").forEach(step => steps[step]());
        return s.mute;
    };
    for (const [story, want] of Object.entries({
        "open": true, "open close": false, "open close open": true, "close": false,
        "press open close": true, "open press press close": true, "open press close": false,
        "open leave close": false, "leave open": false, "open deafen close": true,
        "dictate done": false, "dictate open": true, "dictate open done": true, "dictate open done close": false,
        "dictate open close": true, "dictate open close done": false, "open dictate done": true,
        "open dictate close": true, "open dictate close done": false, "open dictate close open done": true,
        "open dictate done close": false, "press dictate open close done": true
    }))
        assert.equal(muted(story), want, story);
});

// Discord with the plugin in it: `sent` what it posted, `did` what it dispatched.
function discord() {
    const w = { mute: false, deaf: false, channel: "c", volumes: {}, talking: [], did: [], sent: [], store: {}, subs: {}, timers: [] };
    const users = { me: { id: "me", username: "me" }, t: { id: "t", username: "tami", globalName: "Tami", avatar: "h" }, b: { id: "b", username: "benno" } };
    const S = {
        MediaEngineStore: { getSettings: () => ({ mute: w.mute, deaf: w.deaf }), isLocalMute: () => false, getLocalVolume: id => w.volumes[id] ?? 100 },
        SelectedChannelStore: { getVoiceChannelId: () => w.channel },
        ChannelStore: { getChannel: () => ({ name: "Gaming", guild_id: "g" }) },
        UserStore: { getCurrentUser: () => users.me, getUser: id => users[id] },
        GuildMemberStore: { getMember: () => null, getNick: (g, id) => id === "b" ? "Benno" : null },
        RelationshipStore: { getNickname: () => null },
        VoiceStateStore: { getVoiceStatesForChannel: () => ({ me: { userId: "me" }, t: { userId: "t" }, b: { userId: "b", selfMute: true } }) },
        SpeakingStore: { isSpeaking: id => w.talking.includes(id) }
    };
    const dispatch = a => {
        w.did.push(a);
        if (a.type === "AUDIO_TOGGLE_SELF_MUTE")
            w.mute = !w.mute;
        if (a.type === "AUDIO_SET_LOCAL_VOLUME")
            w.volumes[a.userId] = a.volume;
        w.subs[a.type]?.(a);
    };
    class EventSource {
        static OPEN = 1;
        readyState = 1;
        constructor() { w.events = this; }
        close() { w.closed = true; }
    }
    const ctx = {
        shelter: { flux: { dispatcher: { dispatch, subscribe: (t, f) => w.subs[t] = f, unsubscribe: t => delete w.subs[t] }, storesFlat: S }, plugin: { store: w.store } },
        EventSource, setTimeout: f => w.timers.push(f), clearTimeout() {},
        fetch: async (url, o) => w.sent.push(JSON.parse(o.body))
    };
    // As Shelter starts it (its shelter.js: `shelter=>{return ${js}}`).
    w.plugin = vm.runInNewContext("shelter=>{return " + source("parts/voiceCall/discord/plugin.js") + "\n//\n}", ctx)(ctx.shelter);
    w.run = () => w.timers.splice(0).forEach(f => f());
    w.wish = o => { w.events.onmessage({ data: JSON.stringify(o) }); w.run(); };
    w.plugin.onLoad();
    w.events.onopen();
    w.events.onmessage({ data: '{"client": "1", "quiet": false}' });
    w.run();
    return w;
}

test("plugin: says who is in the call, and only when something changed", () => {
    const w = discord();
    assert.deepEqual(w.sent[0].call.members.map(m => [m.name, m.me, !!m.mute]), [["Benno", false, true], ["Tami", false, false], ["me", true, false]]);
    assert.equal(w.sent[0].call.members[1].avatar, "https://cdn.discordapp.com/avatars/t/h.png?size=128");
    w.subs.SPEAKING();
    w.run();
    assert.equal(w.sent.length, 1);
    w.talking = ["t"];
    w.subs.SPEAKING();
    w.run();
    assert.equal(w.sent[1].call.members[1].talking, true);
    w.channel = null;
    w.subs.VOICE_CHANNEL_SELECT();
    w.run();
    assert.equal(w.sent[2].call, null);
});

test("plugin: a volume set from the slider reads back the same", () => {
    const w = discord();
    for (const volume of [0, 35, 100, 150, 200]) {
        w.wish({ do: "volume", id: "t", volume });
        assert.equal(Math.round(w.sent.at(-1).call.members[1].volume), volume);
    }
    assert.ok(Math.abs(w.volumes.t - 199.5) < 0.1, "200% is 6 dB");
});

test("plugin: quiet mutes without a sound and takes back only its own mute", () => {
    const w = discord();
    w.wish({ quiet: true });
    assert.deepEqual([w.mute, w.did[0].playSoundEffect], [true, false]);
    w.wish({ quiet: false });
    assert.equal(w.mute, false);
    w.wish({ do: "mute" });
    w.did.length = 0;
    w.wish({ quiet: true });
    w.wish({ quiet: false });
    assert.deepEqual([w.mute, w.did.length], [true, 0]);
});

test("plugin: switched off, nothing of it stays", () => {
    const w = discord();
    w.wish({ quiet: true });
    w.plugin.onUnload();
    assert.deepEqual([w.mute, w.closed, Object.keys(w.subs).length], [false, true, 0]);
});
