import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/TrackArtService.qml", import.meta.url), "utf8");
const functions = source.match(/^    function \w+\([^\n]*\) \{\n[\s\S]*?^    \}/gm);
const denylist = JSON.parse(source.match(/readonly property var _artHashDenylist: (\[.*\])$/m)?.[1] ?? "null");
const playerSwitchClearMsExpr = source.match(/readonly property int _playerSwitchClearMs:\s*([^\n]+)/)?.[1]?.trim();
if (!functions || !denylist || !playerSwitchClearMsExpr)
    throw new Error("functions, _artHashDenylist, or _playerSwitchClearMs not found in TrackArtService.qml");

function createService(player, timingSettle = 250) {
    const procs = [];
    const deferred = [];
    let ctx;
    const timer = {
        running: false,
        interval: 800,
        start() { this.running = true; },
        restart() { this.running = true; },
        stop() { this.running = false; },
        fire() {
            assert.equal(this.running, true);
            this.running = false;
            ctx._onClearDebounceTriggered();
        }
    };
    const quantizer = {
        source: "",
        colors: ["#112233"]
    };
    ctx = vm.createContext({
        _lastArtUrl: "",
        artwork: { url: "", key: "", source: "", colors: [] },
        _candidateArt: null,
        _quantizedArt: { url: "", colors: [] },
        _largestArt: { key: "", url: "", side: 0 },
        loading: false,
        _pruned: false,
        _resolvedCache: {},
        _resolvedCacheOrder: [],
        _resolvedCacheLimit: Number(source.match(/readonly property int _resolvedCacheLimit:\s*(\d+)/)?.[1] ?? 16),
        _artHashDenylist: denylist,
        _quantizing: false,
        _queuedArtUrl: "",
        Qt: {
            callLater(fn) {
                deferred.push(fn);
            }
        },
        Timing: { settle: timingSettle },
        _emptyArtClearMs: 800,
        _playerSwitchClearMs: vm.runInNewContext(playerSwitchClearMsExpr, { Timing: { settle: timingSettle } }),
        _placeholderArtClearMs: 4000,
        _clearDebounceKey: "",
        _clearDebounce: timer,
        reusedSourceDelay: { running: false, start() { this.running = true; }, stop() { this.running = false; } },
        artUpdate: { stop() {}, restart() {} },
        quantizer,
        activePlayer: player,
        _pendingArtKey: "",
        _pendingSrcUrl: "",
        _requestSerial: 0,
        _lastIssuedSerial: -1,
        Paths: { imagecache: "file:///cache/img", strip: p => p.replace(/^file:\/\//, "") },
        MprisController: { equivalentPlayers: p => (p ? [p] : []) },
        Proc: {
            dmsBin: "/stub/dms",
            runCommand(_id, cmd, cb) {
                if (cmd?.[0] === "find")
                    return;
                procs.push({ cmd, cb });
            }
        }
    });
    Object.defineProperties(ctx, {
        resolvedArtUrl: { get: () => ctx.artwork.url },
        resolvedArtSide: { get: () => (ctx._largestArt.url === ctx.artwork.url ? ctx._largestArt.side : 0) },
        _committedArtKey: { get: () => ctx.artwork.key },
        _committedSrcUrl: { get: () => ctx.artwork.source }
    });
    vm.runInContext(functions.join("\n"), ctx);
    ctx.finishQuantize = () => {
        const src = String(quantizer.source);
        const cols = quantizer.colors.slice();
        ctx._onQuantizerColorsChanged(src, cols);
        ctx._onQuantizerColorsChanged(src, cols);
        while (deferred.length > 0)
            deferred.shift()();
    };
    return { ctx, procs, timer };
}

test("failed local art probe clears loading and allows retrying the same track", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.mpd",
        identity: "MPD",
        trackTitle: "Song A",
        trackArtist: "Artist A",
        trackArtUrl: "file:///tmp/cover.png",
        metadata: { "mpris:trackid": "/track/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    assert.equal(procs.length, 1);

    procs.shift().cb("", 1);
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "");

    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    assert.equal(ctx.loading, true);

    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.artReadyFor(player), true);
});

test("player-switch debounce blanking stale cover keeps loading true while new probe is in flight", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Old",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/old.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "New",
        trackArtist: "B",
        trackArtUrl: "file:///tmp/new.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const { ctx, procs, timer } = createService(playerA, 321);

    ctx._loadCurrentArtwork();
    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 300\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    assert.equal(ctx.loading, false);

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    assert.equal(procs.length, 1);

    ctx._loadCurrentArtwork();
    timer.fire();
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);
});

test("player-switch debounce firing during ColorQuantizer blanks stale art without dropping incoming cover", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Old",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/old.png",
        metadata: { "mpris:trackid": "/a/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.mpv",
        identity: "mpv",
        trackTitle: "New",
        trackArtist: "B",
        trackArtUrl: "file:///tmp/new.png",
        metadata: { "mpris:trackid": "/b/1" }
    };
    const { ctx, procs, timer } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 300\n", 0);
    ctx.finishQuantize();

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 512\n", 0);

    timer.fire();
    assert.equal(ctx.resolvedArtUrl, "");
    assert.equal(ctx.loading, true);

    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    assert.equal(ctx.loading, false);
});

test("failed remote download fallback is not cached in _resolvedCache so revisiting retries download", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "T1",
        trackArtist: "A",
        trackArtUrl: "https://i.scdn.co/image/cover1.jpg",
        metadata: { "mpris:trackid": "/t/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("", 1);
    procs.shift().cb("", 1);
    ctx.finishQuantize();

    player.trackTitle = "T2";
    player.trackArtUrl = "file:///tmp/local2.png";
    player.metadata = { "mpris:trackid": "/t/2" };
    ctx._loadCurrentArtwork();
    procs.shift().cb("cccccccccccccccccccccccccccccccccccccccc 512\n", 0);
    ctx.finishQuantize();

    player.trackTitle = "T1";
    player.trackArtUrl = "https://i.scdn.co/image/cover1.jpg";
    player.metadata = { "mpris:trackid": "/t/1" };
    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
});

test("cached cover hit restores _largestArt side so a late smaller Chrome cover cannot replace it", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.chromium.instance1",
        identity: "Chrome",
        trackTitle: "Track 1",
        trackArtist: "Artist 1",
        trackArtUrl: "file:///tmp/.org.chromium.Chromium.cover1",
        metadata: { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("1111111111111111111111111111111111111111 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtSide, 512);

    player.trackTitle = "Track 2";
    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover2";
    player.metadata = { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track2" };
    ctx._loadCurrentArtwork();
    procs.shift().cb("2222222222222222222222222222222222222222 256\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtSide, 256);

    player.trackTitle = "Track 1";
    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover1_stale_small";
    player.metadata = { "mpris:trackid": "/org/chromium/MediaPlayer2/TrackList/Track1" };
    ctx._loadCurrentArtwork();
    const lateSmallProbe = procs.shift();

    player.trackArtUrl = "file:///tmp/.org.chromium.Chromium.cover1";
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, false);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_1111111111111111111111111111111111111111");
    assert.equal(ctx.resolvedArtSide, 512);

    lateSmallProbe.cb("3333333333333333333333333333333333333333 128\n", 0);
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_1111111111111111111111111111111111111111");
    assert.equal(ctx.resolvedArtSide, 512);
});

test("HTTP(S) track change before artUrl updates defers via reusedSourceDelay and keeps artReadyFor false", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.spotify",
        identity: "Spotify",
        trackTitle: "Track 1",
        trackArtist: "Artist 1",
        trackArtUrl: "https://i.scdn.co/image/t1.jpg",
        metadata: { "mpris:trackid": "/track/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("hit\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.artReadyFor(player), true);

    player.trackTitle = "Track 2";
    player.metadata = { "mpris:trackid": "/track/2" };
    ctx._loadCurrentArtwork();
    assert.equal(ctx.loading, true);
    assert.equal(ctx.artReadyFor(player), false);
});

test("queued ColorQuantizer request runs cleanly after duplicate onColorsChanged emissions", () => {
    const player = {
        dbusName: "org.mpris.MediaPlayer2.mpd",
        identity: "MPD",
        trackTitle: "First",
        trackArtist: "A",
        trackArtUrl: "file:///tmp/first.png",
        metadata: { "mpris:trackid": "/q/1" }
    };
    const { ctx, procs } = createService(player);

    ctx._loadCurrentArtwork();
    procs.shift().cb("1111111111111111111111111111111111111111 512\n", 0);

    player.trackTitle = "Second";
    player.trackArtUrl = "file:///tmp/second.png";
    player.metadata = { "mpris:trackid": "/q/2" };
    ctx._loadCurrentArtwork();
    procs.shift().cb("2222222222222222222222222222222222222222 512\n", 0);

    ctx.finishQuantize();
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_2222222222222222222222222222222222222222");
    assert.equal(ctx.loading, false);
});

test("switching between two non-equivalent players sharing a local cover path probes Player B on disk", () => {
    const playerA = {
        dbusName: "org.mpris.MediaPlayer2.mpd",
        identity: "MPD",
        trackTitle: "MPD Song",
        trackArtist: "Artist A",
        trackArtUrl: "file:///tmp/current_cover.png",
        metadata: { "mpris:trackid": "/mpd/1" }
    };
    const playerB = {
        dbusName: "org.mpris.MediaPlayer2.cmus",
        identity: "cmus",
        trackTitle: "cmus Song",
        trackArtist: "Artist B",
        trackArtUrl: "file:///tmp/current_cover.png",
        metadata: { "mpris:trackid": "/cmus/1" }
    };
    const { ctx, procs } = createService(playerA);

    ctx._loadCurrentArtwork();
    procs.shift().cb("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa 512\n", 0);
    ctx.finishQuantize();

    ctx.activePlayer = playerB;
    ctx._loadCurrentArtwork();
    assert.equal(procs.length, 1);
    assert.equal(ctx.loading, true);

    procs.shift().cb("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb 512\n", 0);
    ctx.finishQuantize();
    assert.equal(ctx.resolvedArtUrl, "file:///cache/img/art_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
});
