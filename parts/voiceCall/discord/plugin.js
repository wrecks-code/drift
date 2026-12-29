(() => {
    // A Shelter plugin (Legcord's built-in client mod): tells drift-voicecall who is in the call and
    // does what Drift's bar asks. Discord's own stores and actions, nothing of the page is touched.
    // Raise `hash` in plugin.json with every change here: Shelter loads it anew only then.
    // This file starts with its code: Shelter runs it as "return <file>", and a comment line first returns nothing.
    const { flux: { dispatcher, storesFlat: S }, plugin: { store } } = shelter;
    const ADDRESS = "http://127.0.0.1:47816";
    const CHANGES = ["VOICE_STATE_UPDATES", "VOICE_CHANNEL_SELECT", "SPEAKING", "AUDIO_TOGGLE_SELF_MUTE", "AUDIO_TOGGLE_SELF_DEAF",
        "AUDIO_SET_SELF_MUTE", "AUDIO_SET_LOCAL_VOLUME", "AUDIO_TOGGLE_LOCAL_MUTE", "GUILD_MEMBER_UPDATE", "CHANNEL_UPDATES", "CONNECTION_OPEN"];
    let events, client, timer, giveUp, last;

    const voice = () => S.MediaEngineStore.getSettings();
    const act = (type, more) => dispatcher.dispatch({ type, context: "default", ...more });
    const toggleMute = sound => act("AUDIO_TOGGLE_SELF_MUTE", { syncRemote: true, playSoundEffect: sound });

    // Discord stores how loud somebody is as an amplitude; its slider, and Drift's, count as the ear does.
    const toSlider = v => v <= 0 ? 0 : v < 100 ? 100 * (v / 100) ** (1 / 2.8) : 100 * (20 * Math.log10(v / 100) / 6 + 1);
    const toAmplitude = v => v <= 0 ? 0 : v < 100 ? 100 * (v / 100) ** 2.8 : 100 * 10 ** ((v / 100 - 1) * 6 / 20);

    function picture(user, guild) {
        const own = guild && S.GuildMemberStore.getMember(guild, user.id)?.avatar;
        const path = own ? `guilds/${guild}/users/${user.id}/avatars/${own}` : user.avatar ? `avatars/${user.id}/${user.avatar}` : "";
        return path && `https://cdn.discordapp.com/${path}.png?size=128`;
    }
    function state() {
        const { mute, deaf } = voice();
        const id = S.SelectedChannelStore.getVoiceChannelId();
        const channel = id && S.ChannelStore.getChannel(id);
        if (!channel)
            return { mute, deaf, call: null };
        const guild = channel.guild_id;
        const self = S.UserStore.getCurrentUser().id;
        const members = Object.values(S.VoiceStateStore.getVoiceStatesForChannel(id)).flatMap(v => {
            const user = S.UserStore.getUser(v.userId);
            if (!user)
                return [];
            const me = user.id === self;
            return [{
                id: user.id,
                name: (guild ? S.GuildMemberStore.getNick(guild, user.id) : S.RelationshipStore.getNickname(user.id)) || user.globalName || user.username,
                avatar: picture(user, guild),
                me,
                mute: me ? mute : v.mute || v.selfMute || v.suppress,
                deaf: me ? deaf : v.deaf || v.selfDeaf,
                talking: S.SpeakingStore.isSpeaking(user.id),
                volume: me ? 100 : S.MediaEngineStore.isLocalMute(user.id) ? 0 : toSlider(S.MediaEngineStore.getLocalVolume(user.id))
            }];
        });
        members.sort((a, b) => a.me - b.me || a.name.localeCompare(b.name));
        return { mute, deaf, call: { name: channel.name || "", members } };
    }
    function send() {
        timer = undefined;
        const now = JSON.stringify(state());
        if (now === last || !client || events.readyState !== EventSource.OPEN)
            return;
        last = now;
        fetch(ADDRESS + "/state?client=" + client, { method: "POST", body: now }).catch(() => last = undefined);
    }
    // After Discord's stores took the change, and at most ten times a second.
    const changed = () => timer ??= setTimeout(send, 100);

    // store.ours: the mute is Drift's, kept over a reload of Discord. A mute or deafen of the user's own is left alone.
    function quiet(on) {
        const { mute, deaf } = voice();
        if (on && !mute && !deaf) {
            store.ours = true;
            toggleMute(false);
        } else if (!on && store.ours) {
            store.ours = false;
            if (mute && !deaf)
                toggleMute(false);
        }
    }
    const wishes = {
        mute: () => toggleMute(true),
        deafen: () => act("AUDIO_TOGGLE_SELF_DEAF", { syncRemote: true }),
        leave: () => dispatcher.dispatch({ type: "VOICE_CHANNEL_SELECT", channelId: null, currentVoiceChannelId: S.SelectedChannelStore.getVoiceChannelId(), video: false, stream: false }),
        volume: ({ id, volume }) => {
            if (S.MediaEngineStore.isLocalMute(id) && volume > 0)
                act("AUDIO_TOGGLE_LOCAL_MUTE", { userId: id });
            act("AUDIO_SET_LOCAL_VOLUME", { userId: id, volume: toAmplitude(volume) });
        }
    };

    return {
        onLoad() {
            events = new EventSource(ADDRESS + "/events");
            events.onopen = () => {
                clearTimeout(giveUp);
                giveUp = undefined;
            };
            events.onmessage = e => {
                const wish = JSON.parse(e.data);
                if (wish.client) {
                    client = wish.client;
                    last = undefined;
                    changed();
                }
                if ("quiet" in wish)
                    quiet(wish.quiet);
                else
                    wishes[wish.do]?.(wish);
            };
            // Drift is gone while it kept the user silent: not for good.
            events.onerror = () => giveUp ??= setTimeout(() => quiet(false), 10000);
            for (const type of CHANGES)
                dispatcher.subscribe(type, changed);
        },
        onUnload() {
            for (const type of CHANGES)
                dispatcher.unsubscribe(type, changed);
            clearTimeout(timer);
            clearTimeout(giveUp);
            events.close();
            quiet(false);
        }
    };
})()
