import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const MediaSources = loadScript(new URL("../Modules/DDash/Media/MediaSources.js", import.meta.url));

function loadMprisController() {
    const source = readFileSync(new URL("../Services/MprisController.qml", import.meta.url), "utf8");
    const MprisPlaybackState = { Stopped: 0, Playing: 1, Paused: 2 };
    const SessionData = {
        pinnedPlayerIdentity: "",
        lastPlayerIdentity: "",
        set(key, value) {
            this[key] = value;
        }
    };
    const state = {
        _appTitleSuffixes: ["youtube", "youtube music", "soundcloud", "spotify", "chrome", "chromium", "firefox", "brave", "vivaldi", "twitch"],
        availablePlayers: [],
        activePlayer: null,
        selectionHoldCount: 0,
        _idleGraceTimer: { running: false },
        get pinnedIdentity() {
            return SessionData.pinnedPlayerIdentity || "";
        },
        MprisPlaybackState,
        SessionData,
        MprisRules: MediaSources
    };
    const context = vm.createContext(state);
    context.root = context;
    for (const [, name, rawArgs, body] of source.matchAll(/^    function (\w+)\(([^)]*)\)(?::\s*[\w<>]+)?\s*\{([\s\S]*?)^    \}/gm)) {
        const args = rawArgs
            .split(",")
            .map(arg => arg.trim().split(":")[0].trim())
            .filter(Boolean)
            .join(", ");
        vm.runInContext(`function ${name}(${args}) {${body}}`, context);
    }
    return context;
}

test("single Zen tab merges MPRIS player and PipeWire stream without duplication", () => {
    const players = [{
        key: "org.mpris.MediaPlayer2.firefox.instance_1_54",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio 📚 beats to relax/study to",
        url: "https://www.youtube.com/watch?v=rFZHOHl-L8A",
        ref: { id: "mpris-zen" }
    }];
    const streams = [{
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "lofi hip hop radio 📚 beats to relax/study to - YouTube",
        ref: { id: "pw-zen" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:" + players[0].key);
    assert.equal(result.length, 1);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].isActive, true);
    assert.deepEqual(result[0].player, { id: "mpris-zen" });
    assert.deepEqual(result[0].stream, { id: "pw-zen" });
    assert.equal(result[0].chipLabel, "Mozilla zen");
    assert.equal(result[0].appId, "zen");
});

test("two simultaneous Zen tabs keep one MPRIS source and one disambiguated stream", () => {
    const players = [{
        key: "org.mpris.MediaPlayer2.firefox.instance_1_54",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        {
            key: "642",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "Rust Async Deep Dive - YouTube",
            ref: { id: "pw-rust" }
        },
        {
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "lofi hip hop radio - YouTube",
            ref: { id: "pw-lofi" }
        }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:" + players[0].key);
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.deepEqual(result[0].stream, { id: "pw-lofi" });
    assert.equal(result[0].chipLabel, "Mozilla zen · lofi hip hop radio");

    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-rust" });
    assert.equal(result[1].chipLabel, "Zen · Rust Async Deep Dive");
});

test("Zen + Spotify produces two MPRIS entries paired to their own streams", () => {
    const players = [
        {
            key: "zen",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "Rust Async Deep Dive",
            url: "https://www.youtube.com/watch?v=2",
            ref: { id: "mpris-zen" }
        },
        {
            key: "spotify",
            identity: "Spotify",
            desktopEntry: "spotify",
            title: "Midnight City",
            url: "https://open.spotify.com/track/1",
            ref: { id: "mpris-spotify" }
        }
    ];
    const streams = [
        { key: "10", appName: "Spotify", binary: "spotify", mediaName: "Spotify", ref: { id: "pw-spotify" } },
        { key: "11", appName: "Zen", binary: "zen-bin", mediaName: "Rust Async Deep Dive - YouTube", ref: { id: "pw-zen" } }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].chipLabel, "Mozilla zen");
    assert.deepEqual(result[0].stream, { id: "pw-zen" });
    assert.equal(result[1].kind, "mpris");
    assert.equal(result[1].chipLabel, "Spotify");
    assert.deepEqual(result[1].stream, { id: "pw-spotify" });
});

test("Zen + scrcpy produces one MPRIS entry and one stream entry", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "lofi hip hop radio",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        { key: "641", appName: "Zen", binary: "zen-bin", mediaName: "lofi hip hop radio - YouTube", ref: { id: "pw-zen" } },
        { key: "653", appName: "scrcpy", binary: "scrcpy", mediaName: "scrcpy", ref: { id: "pw-scrcpy" } }
    ];

    const result = MediaSources.buildSources(players, streams, "stream:653");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].isActive, false);
    assert.equal(result[1].kind, "stream");
    assert.equal(result[1].isActive, true);
    assert.equal(result[1].chipLabel, "scrcpy");
    assert.equal(result[1].appId, "scrcpy");
    assert.deepEqual(result[1].stream, { id: "pw-scrcpy" });
});

test("Zen YouTube hover preview is filtered out unless it is the active player", () => {
    const players = [
        {
            key: "zen-preview",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "Home",
            url: "https://www.youtube.com/?bp=1",
            ref: { id: "preview" }
        },
        {
            key: "spotify",
            identity: "Spotify",
            desktopEntry: "spotify",
            title: "Track",
            url: "",
            ref: { id: "spotify" }
        }
    ];

    const filtered = MediaSources.buildSources(players, [], "mpris:spotify");
    assert.equal(filtered.length, 1);
    assert.equal(filtered[0].chipLabel, "Spotify");

    const keptActive = MediaSources.buildSources(players, [], "mpris:zen-preview");
    assert.equal(keptActive.length, 2);
});

test("resolveAppId normalizes desktop suffixes and Mozilla zen identity", () => {
    assert.equal(MediaSources.resolveAppId("app.zen_browser.zen.desktop", "Mozilla zen", "zen"), "app.zen_browser.zen");
    assert.equal(MediaSources.resolveAppId("", "Mozilla zen", "zen-bin"), "zen");
    assert.equal(MediaSources.resolveAppId("", "Spotify", "spotify"), "Spotify");
});

test("activeSourceIndex resolves explicit key, isActive fallback, and boundary cases", () => {
    const sources = [
        { key: "mpris:1", isActive: false },
        { key: "mpris:2", isActive: true },
        { key: "mpris:3", isActive: false },
        { key: "stream:4", isActive: false }
    ];

    assert.equal(MediaSources.activeSourceIndex([], "mpris:1"), -1);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:1"), 0);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:2"), 1);
    assert.equal(MediaSources.activeSourceIndex(sources, "mpris:3"), 2);
    assert.equal(MediaSources.activeSourceIndex(sources, "stream:4"), 3);
    assert.equal(MediaSources.activeSourceIndex(sources, "missing"), 1);
    assert.equal(MediaSources.activeSourceIndex([{ key: "mpris:1", isActive: false }], "missing"), 0);
});

test("stepLinearIndex clamps cleanly at rail boundaries", () => {
    assert.equal(MediaSources.stepLinearIndex(0, 0, 1), -1);
    assert.equal(MediaSources.stepLinearIndex(4, 0, -1), 0);
    assert.equal(MediaSources.stepLinearIndex(4, 0, 1), 1);
    assert.equal(MediaSources.stepLinearIndex(4, 3, 1), 3);
    assert.equal(MediaSources.stepLinearIndex(4, 3, -1), 2);
});

test("empty inputs and blank metadata are handled safely", () => {
    assert.equal(MediaSources.buildSources([], [], "").length, 0);
    assert.equal(MediaSources.buildSources(null, undefined, "").length, 0);

    const result = MediaSources.buildSources(
        [{ key: "p1", identity: "", desktopEntry: "", title: "", url: "" }],
        [{ key: "s1", appName: "", binary: "", mediaName: "" }],
        ""
    );
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[1].kind, "stream");
});

test("seek-flush contradicting-title veto stops player from stealing sibling stream", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    }];
    const streams = [{
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video A - YouTube",
        ref: { id: "pw-tab1" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].stream, null);
    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-tab1" });
    assert.equal(result[1].hasMprisSibling, true);
});

test("recreated generic stream pairs to player over specific contradicting sibling stream", () => {
    const players = [{
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    }];
    const streams = [
        {
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "Video A - YouTube",
            ref: { id: "pw-tab1" }
        },
        {
            key: "649",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "AudioStream",
            ref: { id: "pw-generic" }
        }
    ];

    const result = MediaSources.buildSources(players, streams, "mpris:zen");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.deepEqual(result[0].stream, { id: "pw-generic" });
    assert.equal(result[1].kind, "stream");
    assert.deepEqual(result[1].stream, { id: "pw-tab1" });
});

test("stabilizeSourceOrder preserves first-seen slot across single-MPRIS browser tab takeover", () => {
    const zenVideoA = {
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video A",
        url: "https://www.youtube.com/watch?v=1",
        ref: { id: "mpris-zen" }
    };
    const zenVideoB = {
        key: "zen",
        identity: "Mozilla zen",
        desktopEntry: "zen",
        title: "Video B",
        url: "https://www.youtube.com/watch?v=2",
        ref: { id: "mpris-zen" }
    };
    const pwVideoA = {
        key: "641",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video A - YouTube",
        ref: { id: "pw-tab1" }
    };
    const pwVideoB = {
        key: "642",
        appName: "Zen",
        binary: "zen-bin",
        mediaName: "Video B - YouTube",
        ref: { id: "pw-tab2" }
    };

    const s1 = MediaSources.buildSources([zenVideoA], [pwVideoA], "mpris:zen");
    const ordered1 = MediaSources.stabilizeSourceOrder(s1, []);
    assert.equal(ordered1.length, 1);
    assert.equal(ordered1[0].title, "Video A");

    const s2 = MediaSources.buildSources([zenVideoB], [pwVideoA, pwVideoB], "mpris:zen");
    const ordered2 = MediaSources.stabilizeSourceOrder(s2, ordered1.map(MediaSources.orderRecord));
    assert.equal(ordered2.length, 2);
    assert.equal(ordered2[0].title, "Video A");
    assert.equal(ordered2[0].kind, "stream");
    assert.equal(ordered2[1].title, "Video B");
    assert.equal(ordered2[1].kind, "mpris");

    const spotify1 = { key: "spotify", identity: "Spotify", desktopEntry: "spotify", title: "Song 1", url: "", ref: { id: "sp" } };
    const spotify2 = { key: "spotify", identity: "Spotify", desktopEntry: "spotify", title: "Song 2", url: "", ref: { id: "sp" } };
    const mixed1 = MediaSources.stabilizeSourceOrder(MediaSources.buildSources([zenVideoA, spotify1], [pwVideoA], "mpris:zen"), []);
    const mixed2 = MediaSources.stabilizeSourceOrder(
        MediaSources.buildSources([zenVideoA, spotify2], [pwVideoA], "mpris:zen"),
        mixed1.map(MediaSources.orderRecord)
    );
    assert.equal(mixed2[0].baseLabel, "Mozilla zen");
    assert.equal(mixed2[1].baseLabel, "Spotify");
});

test("appNamesMatch avoids 2-char substring false positives while allowing exact 2-char match", () => {
    assert.equal(MediaSources.appNamesMatch("in", "", "Audio Input", "audio-input"), false);
    assert.equal(MediaSources.appNamesMatch("qq", "qq", "QQ", "qq"), true);
});

test("stabilizeSourceOrder falls back to key match when player track changes", () => {
    const prev = [
        { key: "stream:10", sig: "zen::title::video a" },
        { key: "mpris:spotify", sig: "spotify::title::old song" }
    ];
    const next = [
        { key: "mpris:spotify", kind: "mpris", appId: "spotify", baseLabel: "Spotify", title: "New Song" },
        { key: "stream:10", kind: "stream", appId: "zen", baseLabel: "Zen", title: "Video A" }
    ];
    const ordered = MediaSources.stabilizeSourceOrder(next, prev);
    assert.deepEqual(Array.from(ordered, x => x.key), ["stream:10", "mpris:spotify"]);
});

test("sourceSignature falls back to entry key for generic titles", () => {
    const generic = { key: "stream:42", appId: "zen", baseLabel: "Zen", title: "AudioStream" };
    assert.equal(MediaSources.sourceSignature(generic), "stream:42");
});

test("duplicate same-app streams with empty titles get numbered labels", () => {
    const streams = [
        { key: "641", appName: "Zen", binary: "zen-bin", mediaName: "", ref: { id: "pw-1" } },
        { key: "642", appName: "Zen", binary: "zen-bin", mediaName: "", ref: { id: "pw-2" } }
    ];
    const result = MediaSources.buildSources([], streams, "stream:641");
    assert.equal(result.length, 2);
    assert.equal(result[0].chipLabel, "Zen 1");
    assert.equal(result[1].chipLabel, "Zen 2");
});

test("stabilizeSourceOrder preserves slots across Chromium, Chrome, and Brave tab takeover", () => {
    const cases = [
        {
            key: "chromium",
            identity: "Chromium",
            desktopEntry: "chromium-browser",
            expectedAppId: "chromium-browser",
            appName: "Chromium",
            binary: "chromium"
        },
        {
            key: "chrome",
            identity: "Google Chrome",
            desktopEntry: "google-chrome-stable",
            expectedAppId: "google-chrome-stable",
            appName: "Google Chrome",
            binary: "chrome"
        },
        {
            key: "brave",
            identity: "Brave",
            desktopEntry: "com.brave.Browser",
            expectedAppId: "com.brave.Browser",
            appName: "Brave",
            binary: "brave"
        }
    ];

    for (const browser of cases) {
        const playerA = {
            key: browser.key,
            identity: browser.identity,
            desktopEntry: browser.desktopEntry,
            title: "First Tab Lecture",
            url: "https://www.youtube.com/watch?v=1",
            ref: { id: "mpris-" + browser.key }
        };
        const playerB = {
            key: browser.key,
            identity: browser.identity,
            desktopEntry: browser.desktopEntry,
            title: "Second Tab Stream",
            url: "https://www.youtube.com/watch?v=2",
            ref: { id: "mpris-" + browser.key }
        };
        const streamA = {
            key: "701",
            appName: browser.appName,
            appId: "audio-card",
            binary: browser.binary,
            mediaName: "First Tab Lecture - YouTube",
            ref: { id: "pw-a" }
        };
        const streamB = {
            key: "702",
            appName: browser.appName,
            appId: "audio-card",
            binary: browser.binary,
            mediaName: "Second Tab Stream - YouTube",
            ref: { id: "pw-b" }
        };

        const ordered1 = MediaSources.stabilizeSourceOrder(
            MediaSources.buildSources([playerA], [streamA], "mpris:" + browser.key),
            []
        );
        assert.equal(ordered1.length, 1, browser.key);
        assert.equal(ordered1[0].title, "First Tab Lecture", browser.key);

        const ordered2 = MediaSources.stabilizeSourceOrder(
            MediaSources.buildSources([playerB], [streamA, streamB], "mpris:" + browser.key),
            ordered1.map(MediaSources.orderRecord)
        );
        assert.equal(ordered2.length, 2, browser.key);
        assert.equal(ordered2[0].kind, "stream", browser.key);
        assert.equal(ordered2[0].title, "First Tab Lecture", browser.key);
        assert.equal(ordered2[0].appId, browser.expectedAppId, browser.key);
        assert.equal(ordered2[1].kind, "mpris", browser.key);
        assert.equal(ordered2[1].title, "Second Tab Stream", browser.key);
    }
});

test("com.spotify.Client does not pair with Steam Client WebHelper", () => {
    assert.equal(MediaSources.normalizeAppToken("com.spotify.Client"), "spotify");
    assert.equal(MediaSources.appNamesMatch("Spotify", "com.spotify.Client", "Steam Client WebHelper", "steamwebhelper"), false);

    const players = [{
        key: "spotify",
        identity: "Spotify",
        desktopEntry: "com.spotify.Client",
        title: "",
        url: "",
        ref: { id: "mpris-spotify" }
    }];
    const streams = [{
        key: "501",
        appName: "Steam Client WebHelper",
        binary: "steamwebhelper",
        mediaName: "Playback",
        ref: { id: "pw-steam" }
    }];

    const result = MediaSources.buildSources(players, streams, "mpris:spotify");
    assert.equal(result.length, 2);
    assert.equal(result[0].kind, "mpris");
    assert.equal(result[0].stream, null);
    assert.equal(result[1].kind, "stream");
    assert.equal(result[1].hasMprisSibling, false);
});

test("appNamesMatch enforces token boundaries and rejects generic single-word collisions", () => {
    assert.equal(MediaSources.appNamesMatch("Music", "org.gnome.Music", "YouTube Music", "youtube-music"), false);
    assert.equal(MediaSources.appNamesMatch("Music", "org.gnome.Music", "GNOME Music", "gnome-music"), true);
    assert.equal(MediaSources.appNamesMatch("Web", "org.gnome.Epiphany", "WEBRTC VoiceEngine", "discord"), false);
    assert.equal(MediaSources.appNamesMatch("Web", "", "WEBRTC VoiceEngine", "webrtc"), false);
    assert.equal(MediaSources.appNamesMatch("Mozilla zen", "zen", "zenity", "zenity"), false);
});

test("MprisController holds selection across unpin and successor, switches on pin, and skips hover previews", () => {
    const mpris = loadMprisController();
    const { MprisPlaybackState, SessionData } = mpris;
    const makePlayer = (identity, state, extra = {}) => Object.assign({
        identity,
        desktopEntry: "",
        playbackState: state,
        isPlaying: state === MprisPlaybackState.Playing,
        canControl: true,
        trackTitle: identity + " Track",
        trackArtist: "Artist",
        trackAlbum: "",
        metadata: {}
    }, extra);

    const zenHover = makePlayer("Mozilla zen", MprisPlaybackState.Playing, {
        desktopEntry: "app.zen_browser.zen",
        metadata: { "xesam:url": "https://www.youtube.com/?bp=1" }
    });
    SessionData.lastPlayerIdentity = "Mozilla zen";
    mpris.availablePlayers = [zenHover];
    mpris._resolveActivePlayer();
    assert.equal(mpris.isFirefoxYoutubeHoverPreview(zenHover), true);
    assert.equal(mpris.activePlayer, null);

    const spotify = makePlayer("Spotify", MprisPlaybackState.Playing);
    const vlc = makePlayer("VLC", MprisPlaybackState.Paused);
    mpris.availablePlayers = [spotify, vlc];
    mpris.addSelectionHold();
    SessionData.pinnedPlayerIdentity = "VLC";
    mpris.setActivePlayer(vlc);

    mpris.setPinned("");
    assert.equal(SessionData.pinnedPlayerIdentity, "");
    assert.equal(mpris.activePlayer, vlc);

    mpris.setActivePlayer(spotify);
    mpris.setPinned("VLC");
    assert.equal(SessionData.pinnedPlayerIdentity, "VLC");
    assert.equal(mpris.activePlayer, vlc);

    mpris.setPinned("NonExistentPlayer");
    assert.equal(mpris.activePlayer, vlc);
    mpris.setPinned("");

    const mpvOld = makePlayer("mpv", MprisPlaybackState.Paused, { dbusName: "org.mpris.MediaPlayer2.mpv.1" });
    const mpvNew = makePlayer("mpv", MprisPlaybackState.Paused, { dbusName: "org.mpris.MediaPlayer2.mpv.2" });
    mpris.availablePlayers = [spotify, mpvOld];
    mpris.setActivePlayer(mpvOld);
    mpris.availablePlayers = [spotify, mpvNew];
    mpris._resolveActivePlayer();
    assert.equal(mpris.activePlayer, mpvNew);

    const spotifySecond = makePlayer("Spotify", MprisPlaybackState.Paused, {
        dbusName: "org.mpris.MediaPlayer2.spotify.2",
        trackTitle: "Second Track"
    });
    mpris.availablePlayers = [spotify, spotifySecond];
    mpris.setActivePlayer(spotify);
    mpris.setPinned("Spotify", spotifySecond);
    assert.equal(mpris.activePlayer, spotifySecond);
    mpris.setPinned("");

    mpris.removeSelectionHold();
    assert.equal(mpris.activePlayer, spotify);
});

test("cross-app substring or app-owned streams are not stolen by unrelated MPRIS players", () => {
    const stolenCheck = MediaSources.buildSources([
        { key: "spotify", identity: "Spotify", desktopEntry: "spotify", title: "Home", url: "", ref: { id: "mpris-spotify" } },
        { key: "chrome", identity: "Google Chrome", desktopEntry: "google-chrome", title: "Other", url: "", ref: { id: "mpris-chrome" } }
    ], [
        { key: "901", appName: "Google Chrome", binary: "chrome", mediaName: "Home Tour - YouTube", ref: { id: "pw-chrome-1" } },
        { key: "902", appName: "Google Chrome", binary: "chrome", mediaName: "Home - YouTube", ref: { id: "pw-chrome-2" } }
    ], "mpris:spotify");

    assert.equal(stolenCheck.length, 4);
    assert.equal(stolenCheck[0].stream, null);
    assert.equal(stolenCheck[1].stream, null);

    const bridgeCheck = MediaSources.buildSources([
        { key: "pbi", identity: "Plasma Browser Integration", desktopEntry: "org.kde.plasma.browser_integration", title: "Never Gonna Give You Up", url: "", ref: { id: "mpris-pbi" } }
    ], [
        { key: "903", appName: "Firefox", binary: "firefox", mediaName: "Never Gonna Give You Up - YouTube", ref: { id: "pw-ff" } }
    ], "mpris:pbi");

    assert.equal(bridgeCheck.length, 1);
    assert.deepEqual(bridgeCheck[0].stream, { id: "pw-ff" });
});

test("GStreamer Playback Stream pairs with its own single-stream MPRIS player", () => {
    const players = [{
        key: "amberol",
        identity: "Amberol",
        desktopEntry: "io.bassi.Amberol",
        title: "Track One",
        url: ""
    }];
    const streams = [{
        key: "77",
        appName: "Amberol",
        appId: "io.bassi.Amberol",
        binary: "amberol",
        mediaName: "Playback Stream"
    }];
    const built = MediaSources.buildSources(players, streams, "mpris:amberol");
    assert.equal(built.length, 1);
    assert.equal(built[0].kind, "mpris");
    assert.ok(built[0].stream);
});

test("Object.prototype names and empty index-0 player keys produce clean labels and mpris:0 key", () => {
    const proto = MediaSources.buildSources([
        { key: "p1", identity: "Constructor", desktopEntry: "constructor", title: "", url: "" }
    ], [], "mpris:p1");
    assert.equal(proto[0].chipLabel, "Constructor");

    const unnamed = MediaSources.buildSources([
        { key: "", identity: "AppA", desktopEntry: "appa", title: "Song A", url: "" },
        { key: "", identity: "AppB", desktopEntry: "appb", title: "Song B", url: "" }
    ], [], "");
    assert.equal(unnamed[0].key, "mpris:0");
    assert.equal(unnamed[1].key, "mpris:1");
});

test("peekOtherSources handles empty/single sources, prioritizes live sources, and computes extraCount", () => {
    const empty = MediaSources.peekOtherSources([], 0, 2, () => true);
    assert.equal(empty.items.length, 0);
    assert.equal(empty.otherCount, 0);
    assert.equal(empty.extraCount, 0);

    const single = MediaSources.peekOtherSources([{ key: "a", live: true }], 0, 2, s => s.live);
    assert.equal(single.items.length, 0);
    assert.equal(single.otherCount, 0);
    assert.equal(single.extraCount, 0);

    const two = MediaSources.peekOtherSources(
        [{ key: "active", live: true }, { key: "other", live: true }],
        0,
        2,
        s => s.live
    );
    assert.equal(two.items.map(s => s.key).join(","), "other");
    assert.equal(two.otherCount, 1);
    assert.equal(two.extraCount, 0);

    const three = MediaSources.peekOtherSources(
        [
            { key: "active", live: false },
            { key: "paused1", live: false },
            { key: "playing1", live: true }
        ],
        0,
        2,
        s => s.live
    );
    assert.equal(three.items.map(s => s.key).join(","), "playing1,paused1");
    assert.equal(three.otherCount, 2);
    assert.equal(three.extraCount, 0);

    const seven = [
        { key: "s0", live: true },
        { key: "s1", live: false },
        { key: "s2", live: true },
        { key: "s3", live: false },
        { key: "s4", live: true },
        { key: "s5", live: false },
        { key: "s6", live: false }
    ];
    const capped = MediaSources.peekOtherSources(seven, 0, 2, s => s.live);
    assert.equal(capped.items.map(s => s.key).join(","), "s2,s4");
    assert.equal(capped.otherCount, 6);
    assert.equal(capped.extraCount, 4);

    const collapsed = MediaSources.peekOtherSources(seven, 0, 0, s => s.live);
    assert.equal(collapsed.items.length, 0);
    assert.equal(collapsed.otherCount, 6);
    assert.equal(collapsed.extraCount, 6);
});

test("layoutSplitSourceHeader collapses single source, absorbs +1, and adapts icon count", () => {
    const baseOpts = {
        seamGap: 2,
        trailPadH: 10,
        iconSpacing: 4,
        chevronSize: 16,
        avatarSize: 18,
        avatarOverlap: 4,
        minLeadWidth: 104,
        extraIconLeadWidth: 168,
        oneDigitBadgeWidth: 28,
        multiDigitBadgeWidth: 34,
        hardMaxIcons: 4,
        badgeMaxIcons: 3
    };

    const single = MediaSources.layoutSplitSourceHeader(0, 360, baseOpts);
    assert.equal(single.showTrailing, false);
    assert.equal(single.peekCount, 0);
    assert.equal(single.extraCount, 0);
    assert.equal(single.trailingWidth, 0);

    const oneOtherWide = MediaSources.layoutSplitSourceHeader(1, 360, baseOpts);
    assert.equal(oneOtherWide.showTrailing, true);
    assert.equal(oneOtherWide.peekCount, 1);
    assert.equal(oneOtherWide.extraCount, 0);

    const oneOtherNarrow = MediaSources.layoutSplitSourceHeader(1, 140, baseOpts);
    assert.equal(oneOtherNarrow.showTrailing, true);
    assert.equal(oneOtherNarrow.peekCount, 0);
    assert.equal(oneOtherNarrow.extraCount, 1);

    const absorbThree = MediaSources.layoutSplitSourceHeader(3, 360, baseOpts);
    assert.equal(absorbThree.peekCount, 3);
    assert.equal(absorbThree.extraCount, 0);

    const absorbFour = MediaSources.layoutSplitSourceHeader(4, 360, baseOpts);
    assert.equal(absorbFour.peekCount, 4);
    assert.equal(absorbFour.extraCount, 0);

    const bentoWide = MediaSources.layoutSplitSourceHeader(6, 360, baseOpts);
    assert.equal(bentoWide.peekCount, 3);
    assert.equal(bentoWide.extraCount, 3);

    const bentoStepDown = MediaSources.layoutSplitSourceHeader(6, 250, {
        ...baseOpts,
        extraIconLeadWidth: 180
    });
    assert.equal(bentoStepDown.peekCount, 2);
    assert.equal(bentoStepDown.extraCount, 4);

    const bentoCollapsed = MediaSources.layoutSplitSourceHeader(6, 150, baseOpts);
    assert.equal(bentoCollapsed.peekCount, 0);
    assert.equal(bentoCollapsed.extraCount, 6);

    const materialWide = MediaSources.layoutSplitSourceHeader(6, 600, {
        ...baseOpts,
        extraIconLeadWidth: 240,
        badgeMaxIcons: 4
    });
    assert.equal(materialWide.peekCount, 4);
    assert.equal(materialWide.extraCount, 2);
});

test("buildSources preserves synthetic mpris index key when an earlier hover preview is filtered out", () => {
    const built = MediaSources.buildSources([
        { key: "", identity: "Mozilla zen", desktopEntry: "zen", title: "Preview", url: "https://www.youtube.com/" },
        { key: "", identity: "Spotify", desktopEntry: "spotify", title: "Track", url: "" }
    ], [], "mpris:1");
    assert.equal(built.length, 1);
    assert.equal(built[0].key, "mpris:1");
    assert.equal(built[0].isActive, true);
});

test("resolveSourceStatus gates live state and icons on audible playback", () => {
    const statusOf = state => ({ ...MediaSources.resolveSourceStatus(state) });

    assert.deepEqual(statusOf({
        kind: "mpris",
        playbackState: "playing",
        hasStreamAudio: true,
        streamMuted: false,
        streamVolume: 0.7,
        playerVolumeMuted: false
    }), {
        icon: "graphic_eq",
        stateKey: "playing",
        live: true,
        cavaActive: true,
        appFallbackIcon: "music_note"
    });

    assert.deepEqual(statusOf({
        kind: "mpris",
        playbackState: "paused",
        hasStreamAudio: false,
        playerVolumeMuted: false
    }), {
        icon: "pause",
        stateKey: "paused",
        live: false,
        cavaActive: false,
        appFallbackIcon: "music_note"
    });

    assert.deepEqual(statusOf({
        kind: "mpris",
        playbackState: "stopped",
        hasStreamAudio: false,
        playerVolumeMuted: false
    }), {
        icon: "music_note",
        stateKey: "stopped",
        live: false,
        cavaActive: false,
        appFallbackIcon: "music_note"
    });

    assert.deepEqual(statusOf({
        kind: "mpris",
        playbackState: "playing",
        hasStreamAudio: true,
        streamMuted: true,
        streamVolume: 0.8,
        playerVolumeMuted: false
    }), {
        icon: "volume_off",
        stateKey: "muted",
        live: false,
        cavaActive: false,
        appFallbackIcon: "music_note"
    });

    assert.deepEqual(statusOf({
        kind: "mpris",
        playbackState: "playing",
        hasStreamAudio: false,
        playerVolumeMuted: true
    }), {
        icon: "music_off",
        stateKey: "muted",
        live: false,
        cavaActive: false,
        appFallbackIcon: "music_note"
    });

    assert.deepEqual(statusOf({
        kind: "stream",
        hasStreamAudio: false,
        held: true
    }), {
        icon: "volume_up",
        stateKey: "active",
        live: true,
        cavaActive: false,
        appFallbackIcon: "volume_up"
    });

    assert.deepEqual(statusOf({
        kind: "stream",
        hasStreamAudio: true,
        streamMuted: false,
        streamVolume: 0.2
    }), {
        icon: "volume_down",
        stateKey: "active",
        live: true,
        cavaActive: false,
        appFallbackIcon: "volume_down"
    });
});

test("layoutSourceStrip promotes labeled siblings in wide Material and keeps fixed-order window when narrow", () => {
    const metrics = {
        gap: 2,
        fullWidth: 32,
        oneDigitOverflowWidth: 58,
        multiDigitOverflowWidth: 66,
        minActiveWidth: 112,
        comfortActiveWidth: 140,
        minLabeledWidth: 118,
        maxLabeledWidth: 140,
        maxActiveWidth: 282,
        labeledBudgetRatio: 0.82
    };

    const single = MediaSources.layoutSourceStrip(1, 0, 614, metrics, 0);
    assert.equal(single.showOverflow, false);
    assert.equal(single.slots[0].tier, "active");
    assert.equal(single.slots[0].targetWidth, 614);

    const matFour = MediaSources.layoutSourceStrip(4, 1, 614, metrics, 0);
    assert.equal(matFour.showOverflow, false);
    assert.equal(matFour.slots[1].tier, "active");
    assert.equal(matFour.slots[0].tier, "labeled");
    assert.equal(matFour.slots[2].tier, "labeled");
    assert.equal(matFour.slots[3].tier, "labeled");
    assert.ok(matFour.totalMaxWidth <= Math.floor(614 * 0.82));

    const wideMetrics = { ...metrics, maxActiveWidth: 307 };
    const matFourStart = MediaSources.layoutSourceStrip(4, 0, 668, wideMetrics, 0);
    const matFourEnd = MediaSources.layoutSourceStrip(4, 3, 668, wideMetrics, 0);
    assert.equal(matFourStart.slots[1].tier, "labeled");
    assert.equal(matFourStart.slots[2].tier, "labeled");
    assert.equal(matFourStart.slots[3].tier, "labeled");
    assert.equal(matFourEnd.slots[0].tier, "labeled");
    assert.equal(matFourEnd.slots[1].tier, "labeled");
    assert.equal(matFourEnd.slots[2].tier, "labeled");
    assert.ok(matFourStart.totalMaxWidth <= Math.floor(668 * 0.82));
    assert.ok(matFourEnd.totalMaxWidth <= Math.floor(668 * 0.82));

    const matFive = MediaSources.layoutSourceStrip(5, 2, 614, metrics, 0);
    assert.equal(matFive.showOverflow, false);
    assert.equal(matFive.slots[2].tier, "active");
    assert.equal(matFive.slots[0].tier, "full");
    assert.equal(matFive.slots[0].targetWidth, 32);

    const extraWideActiveCap = Math.round(820 * 0.46);
    const matFiveWide = MediaSources.layoutSourceStrip(5, 0, 820, { ...metrics, maxActiveWidth: extraWideActiveCap }, 0);
    assert.equal(matFiveWide.showOverflow, false);
    assert.equal(matFiveWide.slots[0].tier, "active");
    assert.equal(matFiveWide.slots[0].targetWidth, extraWideActiveCap);
    assert.equal(matFiveWide.slots[1].tier, "full");
    assert.equal(matFiveWide.slots[1].targetWidth, 32);

    const matSeven = MediaSources.layoutSourceStrip(7, 4, 614, metrics, 0);
    assert.equal(matSeven.showOverflow, false);
    assert.equal(matSeven.hiddenCount, 0);
    assert.equal(matSeven.slots[4].tier, "active");
    assert.equal(matSeven.slots[0].tier, "full");
    assert.equal(matSeven.slots[0].targetWidth, 32);
    assert.ok(matSeven.totalMaxWidth <= 614);

    const narrowSeven = MediaSources.layoutSourceStrip(7, 5, 300, { ...metrics, maxActiveWidth: 140 }, 0);
    assert.equal(narrowSeven.showOverflow, true);
    assert.ok(narrowSeven.hiddenCount > 0);
    assert.ok(narrowSeven.start <= 5 && narrowSeven.end >= 5);
    assert.equal(narrowSeven.slots[5].tier, "active");
    assert.equal(narrowSeven.slots[0].tier, "hidden");
    assert.ok(narrowSeven.totalMaxWidth <= 300);
});

test("shouldShowTrailingStatus suppresses duplicate fallback bookend icons only", () => {
    const activeStream = MediaSources.resolveSourceStatus({
        kind: "stream",
        hasStreamAudio: true,
        streamMuted: false,
        streamVolume: 0.7
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(activeStream, true), false);
    assert.equal(MediaSources.shouldShowTrailingStatus(activeStream, false), true);

    const mutedStream = MediaSources.resolveSourceStatus({
        kind: "stream",
        hasStreamAudio: true,
        streamMuted: true,
        streamVolume: 0.5
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(mutedStream, true), false);
    assert.equal(MediaSources.shouldShowTrailingStatus(mutedStream, false), true);

    const stoppedMpris = MediaSources.resolveSourceStatus({
        kind: "mpris",
        playbackState: "stopped",
        hasStreamAudio: false,
        playerVolumeMuted: false
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(stoppedMpris, true), false);
    assert.equal(MediaSources.shouldShowTrailingStatus(stoppedMpris, false), true);

    const pausedMpris = MediaSources.resolveSourceStatus({
        kind: "mpris",
        playbackState: "paused",
        hasStreamAudio: false,
        playerVolumeMuted: false
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(pausedMpris, true), true);

    const mutedMpris = MediaSources.resolveSourceStatus({
        kind: "mpris",
        playbackState: "playing",
        hasStreamAudio: false,
        playerVolumeMuted: true
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(mutedMpris, true), true);

    const playingMpris = MediaSources.resolveSourceStatus({
        kind: "mpris",
        playbackState: "playing",
        hasStreamAudio: true,
        streamMuted: false,
        streamVolume: 0.7,
        playerVolumeMuted: false
    });
    assert.equal(MediaSources.shouldShowTrailingStatus(playingMpris, true), true);
    assert.equal(MediaSources.shouldShowTrailingStatus(null, true), false);
});
