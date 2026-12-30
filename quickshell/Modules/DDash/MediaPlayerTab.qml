import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.Modules.DDash.Media
import "Media/MediaSources.js" as MediaSources

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property real stableLength: MprisController.activePlayerStableLength
    property var allPlayers: MprisController.availablePlayers
    property bool live: Window.window?.visible ?? false
    property bool audioRefHeld: false
    property bool selectionHoldHeld: false
    property string entryId: "media"
    readonly property var options: DashRegistry.resolvedOptions(entryId)
    readonly property string playerStyle: options?.playerStyle ?? MediaOptions.defaultPlayerStyle
    readonly property string sourceStyle: options?.sourceStyle ?? MediaOptions.defaultSourceStyle
    readonly property bool lyricsEnabled: (options?.lyrics ?? MediaOptions.defaults.lyrics) && DMSService.capabilities.includes("lyrics")
    readonly property bool smoothLyrics: options?.smoothLyrics ?? MediaOptions.defaults.smoothLyrics
    property bool lyricsOpen: false
    // Up while the tab brings its lyrics back, so the art view takes them without the toggle transition.
    property bool lyricsRestoring: false
    property Item lyricsFocusTarget: null
    property Item lyricsOpener: null
    property Item lyricsSourceButton: null
    readonly property var presentation: mediaPresentation.current
    readonly property bool idle: !presentation
    property bool wallpaperEnabled: MediaOptions.albumArtBackdrop
    property string panel: ""
    property Item panelOpener: null
    property Item contentViewport: null
    property string focusedStreamKey: ""
    property string focusedStreamSig: ""
    readonly property bool blocksTabNavigation: panel !== ""
    property bool isSeeking: false
    property bool seekSettling: false
    property var previousVolumes: ({})

    readonly property Item focusTarget: mediaChrome.item?.focusTarget ?? null
    readonly property Item previousFocusTarget: mediaChrome.item?.previousFocusTarget ?? null

    readonly property bool __isChromeBrowser: {
        if (!activePlayer?.identity)
            return false;
        const id = activePlayer.identity.toLowerCase();
        return id.includes("chrome") || id.includes("chromium");
    }
    readonly property var rawPlaybackStreams: live ? (AudioService.pipewireNodes || []).filter(node => node && node.audio && node.isSink && node.isStream && !AudioService.isOwnStream(node)) : []
    readonly property var rawStreamInputs: rawPlaybackStreams.map(n => ({
        key: String(n.id ?? n.name ?? ""),
        appName: n.properties?.["application.name"] || AudioService.displayName(n),
        appId: MediaSources.sanitizeStreamAppId(n.properties?.["application.id"], n.properties?.["application.icon-name"]),
        binary: n.properties?.["application.process.binary"] || "",
        mediaName: n.properties?.["media.name"] || "",
        ref: n
    }))
    readonly property var validHeldStreams: (railCache.heldStreams || []).filter(h => !!h && !!h.key)
    readonly property var effectiveStreamInputs: live && validHeldStreams.length > 0 ? rawStreamInputs.concat(validHeldStreams) : rawStreamInputs
    readonly property string desiredActiveSourceKey: focusedStreamKey !== "" ? focusedStreamKey : MediaSources.mprisKey(activePlayer)
    readonly property var builtSources: {
        if (!live)
            return [];
        const players = selectablePlayers().map(p => ({
            key: p.dbusName || p.identity || "",
            identity: p.identity || "",
            desktopEntry: ("desktopEntry" in p && p.desktopEntry) ? String(p.desktopEntry) : "",
            title: MprisController.displayTrackTitle(p),
            url: (p.metadata?.["xesam:url"] || "").toString(),
            ref: p
        }));
        return MediaSources.buildSources(players, effectiveStreamInputs, desiredActiveSourceKey);
    }
    property var mediaSources: []
    readonly property var focusedStreamEntry: {
        if (focusedStreamKey !== "")
            return mediaSources.find(s => s.kind === "stream" && s.key === focusedStreamKey)
                ?? (focusedStreamSig !== "" ? (mediaSources.find(s => s.kind === "stream" && !!s.stream && MediaSources.sourceSignature(s) === focusedStreamSig) ?? null) : null);
        if (!activePlayer)
            return mediaSources.find(s => s.kind === "stream" && s.isActive && !!s.stream)
                ?? mediaSources.find(s => s.kind === "stream" && !!s.stream)
                ?? null;
        return null;
    }
    readonly property var effectiveStream: focusedStreamEntry?.stream ?? null
    readonly property bool streamFocused: !!focusedStreamEntry
    readonly property string activeSourceKey: focusedStreamEntry ? focusedStreamEntry.key : MediaSources.mprisKey(activePlayer)
    readonly property int focusedSourceIndex: MediaSources.activeSourceIndex(mediaSources || [], activeSourceKey)
    readonly property var focusedSourceEntry: focusedSourceIndex >= 0 ? ((mediaSources || [])[focusedSourceIndex] ?? null) : null
    readonly property int silenceableOtherCount: (mediaSources || []).filter(s => s.key !== activeSourceKey && canSilenceSource(s)).length
    readonly property bool hasSilenceableOthers: silenceableOtherCount > 0 && (silenceableOtherCount >= 2 || isSourceLive(focusedSourceEntry))

    readonly property bool useArtAccent: !streamFocused && MediaAccentService.artAccent
    readonly property color accent: useArtAccent ? MediaAccentService.accent : Theme.primary
    // on<Role> next to a <role> property parses as a signal handler; Binding assigns them cleanly.
    property color onAccent
    readonly property color accentContainer: useArtAccent ? MediaAccentService.accentContainer : Theme.primaryContainer
    property color onAccentContainer
    readonly property color accentSecondaryContainer: useArtAccent ? MediaAccentService.accentSecondaryContainer : Theme.secondaryContainer
    property color onAccentSecondaryContainer
    readonly property color accentTrack: useArtAccent ? MediaAccentService.accentTrack : Theme.withAlpha(Theme.primary, 0.28)
    readonly property color accentRail: useArtAccent ? MediaAccentService.accentRail : Theme.blend(Theme.outline, Theme.primary, 0.3)
    readonly property color accentSubtle: useArtAccent ? MediaAccentService.accentSubtle : Theme.withAlpha(Theme.primary, 0.55)
    readonly property color readableHighlight: useArtAccent
        ? MediaAccentService.readableHighlight
        : MediaAccentService.contrastTo(Theme.tertiary, Theme.onSurface, Theme.withAlpha(Theme.cardSurface, 1), 4.5)
    readonly property color focusRing: useArtAccent ? MediaAccentService.focusRing : Theme.focusRingColor

    readonly property bool usePlayerVolume: !streamFocused && !!(activePlayer && activePlayer.volumeSupported && !__isChromeBrowser)
    readonly property var activePairedStream: (!streamFocused && focusedSourceEntry?.kind === "mpris") ? (focusedSourceEntry.stream ?? null) : null
    readonly property bool pairedStreamSilent: !!activePairedStream?.audio && AudioService.isSilent(activePairedStream)
    readonly property var volumeStream: streamFocused ? effectiveStream : (!usePlayerVolume && activePairedStream?.audio ? activePairedStream : null)
    readonly property bool useStreamVolume: !!volumeStream?.audio
    readonly property bool hasDedicatedVolume: streamFocused || usePlayerVolume || useStreamVolume
    readonly property bool volumeAvailable: streamFocused ? !!effectiveStream?.audio : !!(usePlayerVolume || useStreamVolume || (AudioService.sink && AudioService.sink.audio))
    readonly property real reportedVolume: useStreamVolume ? AudioService.getNodeVolume(volumeStream) : (usePlayerVolume ? activePlayer.volume : AudioService.getNodeVolume(AudioService.sink))
    readonly property real currentVolume: pendingVolume >= 0 ? pendingVolume : reportedVolume
    readonly property real maxVolumePercent: useStreamVolume ? AudioService.getMaxVolumePercent(volumeStream) : (usePlayerVolume ? 100 : AudioService.sinkMaxVolume)
    readonly property bool volumeMuted: streamFocused ? (!effectiveStream || AudioService.isSilent(effectiveStream)) : (useStreamVolume ? AudioService.isSilent(volumeStream) : (usePlayerVolume ? (currentVolume === 0 || pairedStreamSilent) : AudioService.sinkSilent))

    // MPRIS volume round-trips through the player, so successive steps would each read a stale
    // activePlayer.volume and collapse into one. Drive them from the value we last asked for.
    property real pendingVolume: -1

    onReportedVolumeChanged: {
        if (pendingVolume >= 0 && Math.abs(reportedVolume - pendingVolume) < 0.005)
            clearPendingVolume();
    }

    onUsePlayerVolumeChanged: clearPendingVolume()
    onUseStreamVolumeChanged: clearPendingVolume()
    onActivePlayerChanged: {
        clearPendingVolume();
        if (activePlayer && !streamFocused)
            restoreLyrics();
    }
    onStreamFocusedChanged: {
        clearPendingVolume();
        if (streamFocused) {
            lyricsOpen = false;
            return;
        }
        if (activePlayer)
            restoreLyrics();
    }
    onActiveSourceKeyChanged: clearPendingVolume()

    implicitWidth: DashMetrics.contentWidthFor(SettingsData.showWeekNumber, DashMetrics.panelColumnsFor(entryId))
    implicitHeight: mediaChrome.item?.implicitHeight ?? DashMetrics.tabMinHeight

    onPlayerStyleChanged: {
        const hadStream = streamFocused;
        panel = "";
        lyricsOpen = false;
        focusedStreamKey = "";
        focusedStreamSig = "";
        isSeeking = false;
        seekSettling = false;
        seekGraceTimer.stop();
        if (!hadStream)
            restoreLyrics();
    }

    onIsSeekingChanged: {
        if (isSeeking) {
            seekSettling = true;
            seekGraceTimer.stop();
            return;
        }
        seekGraceTimer.restart();
    }

    onBuiltSourcesChanged: syncMediaSources()

    onRawStreamInputsChanged: {
        const current = rawStreamInputs || [];
        if (!live) {
            railCache.heldStreams = [];
            railCache.lastStreams = [];
            streamHoldTimer.stop();
            return;
        }
        const snapshots = current.map(s => _streamSnapshot(s));
        const currentKeys = {};
        const currentSigs = {};
        for (let i = 0; i < current.length; i++) {
            const s = current[i];
            currentKeys[s.key] = true;
            const sig = MediaSources.contentSignature(s.appId, s.mediaName, s.appName, s.binary);
            if (sig)
                currentSigs[sig] = true;
        }
        const candidates = (railCache.lastStreams || []).concat(railCache.heldStreams || []);
        const missing = [];
        const seenMissing = {};
        for (let i = 0; i < candidates.length; i++) {
            const c = candidates[i];
            if (!c || !c.key || seenMissing[c.key] || currentKeys[c.key])
                continue;
            const sig = MediaSources.contentSignature(c.appId, c.mediaName, c.appName, c.binary);
            if (sig && currentSigs[sig])
                continue;
            seenMissing[c.key] = true;
            missing.push(_streamSnapshot(c));
        }
        if (missing.length > 0 && (isSeeking || seekSettling)) {
            railCache.heldStreams = missing;
            streamHoldTimer.restart();
        } else if (missing.length === 0 && railCache.heldStreams.length > 0) {
            railCache.heldStreams = [];
            streamHoldTimer.stop();
        }
        railCache.lastStreams = snapshots;
    }

    onLyricsEnabledChanged: {
        if (lyricsEnabled) {
            restoreLyrics();
            return;
        }
        lyricsOpen = false;
    }

    onIdleChanged: {
        if (!idle)
            return;
        panel = "";
        isSeeking = false;
        seekSettling = false;
        seekGraceTimer.stop();
    }

    onLyricsOpenChanged: {
        if (lyricsOpen) {
            lyricsFocusTimer.stop();
            return;
        }
        lyricsFocusTimer.restart();
        if (panel === "lyrics")
            panel = "";
    }

    Timer {
        id: lyricsFocusTimer
        interval: 0
        onTriggered: {
            if (!root.live || !root.lyricsOpener?.visible || !root.lyricsOpener.enabled)
                return;
            if (typeof root.lyricsOpener.requestFocus === "function") {
                root.lyricsOpener.requestFocus(false, Qt.OtherFocusReason);
                return;
            }
            root.lyricsOpener.forceActiveFocus(Qt.OtherFocusReason);
        }
    }

    Timer {
        id: pendingVolumeTimer
        interval: DashMetrics.mediaVolumeEchoTimeout
        onTriggered: root.pendingVolume = -1
    }

    Timer {
        id: seekGraceTimer
        interval: DashMetrics.mediaPlayerLossGraceInterval
        onTriggered: root.seekSettling = false
    }

    Timer {
        id: streamHoldTimer
        interval: DashMetrics.mediaPlayerLossGraceInterval
        onTriggered: railCache.heldStreams = []
    }

    QtObject {
        id: railCache
        property var orderRecords: []
        property var lastStreams: []
        property var heldStreams: []
    }

    MediaPresentation {
        id: mediaPresentation
        player: root
    }

    Binding {
        target: root
        property: "onAccent"
        value: root.useArtAccent ? MediaAccentService.onAccent : Theme.onPrimary
    }

    Binding {
        target: root
        property: "onAccentContainer"
        value: root.useArtAccent ? MediaAccentService.onAccentContainer : Theme.onPrimaryContainer
    }

    Binding {
        target: root
        property: "onAccentSecondaryContainer"
        value: root.useArtAccent ? MediaAccentService.onAccentSecondaryContainer : Theme.onSecondaryContainer
    }

    function _streamSnapshot(streamInput) {
        return {
            key: streamInput.key,
            appName: streamInput.appName,
            appId: streamInput.appId,
            binary: streamInput.binary,
            mediaName: streamInput.mediaName,
            ref: null,
            held: true
        };
    }

    function syncMediaSources() {
        if (!live) {
            mediaSources = [];
            return;
        }
        const prevEffectiveStream = effectiveStream;
        const ordered = MediaSources.stabilizeSourceOrder(builtSources, railCache.orderRecords);
        railCache.orderRecords = ordered.map(entry => MediaSources.orderRecord(entry));
        pruneSavedVolumes(ordered);
        let streamKeyChanged = false;
        if (focusedStreamKey !== "" && !ordered.some(s => s.kind === "stream" && s.key === focusedStreamKey)) {
            const remapped = focusedStreamSig !== ""
                ? ordered.find(s => s.kind === "stream" && !!s.stream && MediaSources.sourceSignature(s) === focusedStreamSig)
                : null;
            if (remapped) {
                streamKeyChanged = true;
                mediaSources = ordered;
                focusedStreamKey = remapped.key;
            } else {
                const promoted = ordered.find(s => s.kind === "mpris" && s.player && (
                    (prevEffectiveStream !== null && s.stream === prevEffectiveStream)
                    || (focusedStreamSig !== "" && MediaSources.sourceSignature(s) === focusedStreamSig)
                ));
                streamKeyChanged = true;
                if (promoted)
                    MprisController.setActivePlayer(promoted.player);
                else if (ordered.length === 0)
                    mediaSources = [];
                focusedStreamKey = "";
                focusedStreamSig = "";
            }
        }
        if (!streamKeyChanged)
            mediaSources = ordered;
    }

    function noteSeek() {
        seekSettling = true;
        seekGraceTimer.restart();
    }

    function syncAudioRef(wanted) {
        if (wanted === audioRefHeld)
            return;
        audioRefHeld = wanted;
        if (wanted) {
            AudioService.addRef();
            return;
        }
        AudioService.removeRef();
    }

    function syncSelectionHold(wanted) {
        if (wanted === selectionHoldHeld)
            return;
        selectionHoldHeld = wanted;
        if (wanted) {
            MprisController.addSelectionHold();
            return;
        }
        MprisController.removeSelectionHold();
    }

    Component.onCompleted: {
        syncAudioRef(live);
        syncSelectionHold(live);
        syncMediaSources();
    }
    Component.onDestruction: {
        syncAudioRef(false);
        syncSelectionHold(false);
    }

    onLiveChanged: {
        syncAudioRef(live);
        syncSelectionHold(live);
        if (live) {
            syncMediaSources();
            restoreLyrics();
            return;
        }
        panel = "";
        focusedStreamKey = "";
        focusedStreamSig = "";
        previousVolumes = ({});
        seekSettling = false;
        seekGraceTimer.stop();
        railCache.heldStreams = [];
        railCache.lastStreams = [];
        streamHoldTimer.stop();
        if (!(Window.window?.visible ?? false))
            lyricsOpen = false;
    }

    function cycleFocus(backwards) {
        return mediaChrome.item?.cycleFocus(backwards) ?? false;
    }

    function selectablePlayers() {
        return (allPlayers || []).filter(p => p && (p === activePlayer || !MprisController.isIdle(p)));
    }

    function activateSource(source) {
        if (!source)
            return;
        if (source.kind === "mpris" && source.player) {
            focusedStreamKey = "";
            focusedStreamSig = "";
            MprisController.setActivePlayer(source.player);
            restoreLyrics();
            return;
        }
        if (source.kind === "stream" && source.stream) {
            focusedStreamKey = source.key;
            focusedStreamSig = MediaSources.sourceSignature(source);
        }
    }

    function toggleSourcePlayback(source) {
        if (!source)
            return;
        if (source.kind === "mpris" && source.player) {
            const p = source.player;
            SessionData.suppressOSDTemporarily();
            if (p.canTogglePlaying) {
                p.togglePlaying();
                return;
            }
            if (p.playbackState === MprisPlaybackState.Playing && p.canPause)
                p.pause();
            else if (p.canPlay)
                p.play();
            return;
        }
        if (source.kind === "stream" && source.stream?.audio) {
            SessionData.suppressOSDTemporarily();
            const vol = AudioService.getNodeVolume(source.stream);
            if (vol === 0) {
                const saved = savedVolumeFor(source.key);
                const restore = saved > 0 ? saved : 0.5;
                AudioService.setNodeVolume(source.stream, restore);
                source.stream.audio.muted = false;
                return;
            }
            if (!source.stream.audio.muted)
                saveVolumeFor(source.key, vol);
            source.stream.audio.muted = !source.stream.audio.muted;
        }
    }

    function entryStatus(entry) {
        if (!entry) {
            const p = activePlayer ?? null;
            if (p && !streamFocused) {
                const pb = p.playbackState === MprisPlaybackState.Playing
                    ? "playing"
                    : (p.playbackState === MprisPlaybackState.Paused ? "paused" : "stopped");
                return MediaSources.resolveSourceStatus({
                    kind: "mpris",
                    playbackState: pb,
                    hasStreamAudio: false,
                    streamMuted: false,
                    streamVolume: 0,
                    held: false,
                    playerVolumeMuted: usePlayerVolume && !(currentVolume > 0)
                });
            }
            if (streamFocused) {
                return MediaSources.resolveSourceStatus({
                    kind: "stream",
                    playbackState: "stopped",
                    hasStreamAudio: !!effectiveStream?.audio,
                    streamMuted: volumeMuted,
                    streamVolume: currentVolume,
                    held: false,
                    playerVolumeMuted: false
                });
            }
            return MediaSources.resolveSourceStatus(null);
        }
        const entryIsMpris = entry.kind === "mpris" && !!entry.player;
        const stream = entry.stream ?? null;
        const audio = stream?.audio ?? null;
        const hasStreamAudio = !!audio;
        const streamMuted = hasStreamAudio && !!audio.muted;
        const streamVolume = hasStreamAudio ? AudioService.getNodeVolume(stream) : 0;
        if (entryIsMpris) {
            const p = entry.player;
            const pb = p.playbackState === MprisPlaybackState.Playing
                ? "playing"
                : (p.playbackState === MprisPlaybackState.Paused ? "paused" : "stopped");
            const id = String(p.identity ?? "").toLowerCase();
            const isChrome = id.includes("chrome") || id.includes("chromium");
            const isActPlayer = !streamFocused && p === activePlayer;
            const playerVolSupported = isActPlayer ? usePlayerVolume : (!!p.volumeSupported && !isChrome);
            const playerVol = isActPlayer ? currentVolume : (p.volume ?? 1);
            const playerVolumeMuted = playerVolSupported && !(playerVol > 0);
            return MediaSources.resolveSourceStatus({
                kind: "mpris",
                playbackState: pb,
                hasStreamAudio: hasStreamAudio,
                streamMuted: streamMuted,
                streamVolume: streamVolume,
                held: false,
                playerVolumeMuted: playerVolumeMuted
            });
        }
        return MediaSources.resolveSourceStatus({
            kind: "stream",
            playbackState: "stopped",
            hasStreamAudio: hasStreamAudio,
            streamMuted: streamMuted,
            streamVolume: streamVolume,
            held: !!entry.held,
            playerVolumeMuted: false
        });
    }

    function isSourceLive(entry) {
        return entryStatus(entry).live;
    }

    function sourceStateLabel(stateKey) {
        if (stateKey === "playing")
            return I18n.tr("Playing", "Audio output currently playing media");
        if (stateKey === "paused")
            return I18n.tr("Paused");
        if (stateKey === "muted")
            return I18n.tr("Muted");
        if (stateKey === "active")
            return I18n.tr("Active", "Unmuted audio stream status");
        return I18n.tr("Stopped");
    }

    function canSilenceSource(entry) {
        if (!entry || !isSourceLive(entry))
            return false;
        if (entry.kind === "mpris")
            return !!(entry.player?.canPause || entry.player?.canTogglePlaying || (entry.stream?.audio && !AudioService.isSilent(entry.stream)));
        return !!(entry.stream?.audio && !AudioService.isSilent(entry.stream));
    }

    function pauseOtherSources() {
        const list = mediaSources || [];
        let suppressed = false;
        for (let i = 0; i < list.length; i++) {
            const entry = list[i];
            if (!entry || entry.key === activeSourceKey || !canSilenceSource(entry))
                continue;
            if (!suppressed) {
                SessionData.suppressOSDTemporarily();
                suppressed = true;
            }
            if (entry.kind === "mpris") {
                if (entry.player?.canPause)
                    entry.player.pause();
                else if (entry.player?.canTogglePlaying)
                    entry.player.togglePlaying();
                else if (entry.stream?.audio)
                    entry.stream.audio.muted = true;
                continue;
            }
            if (entry.stream?.audio)
                entry.stream.audio.muted = true;
        }
    }

    function outputStatus(node) {
        if (node !== AudioService.sink)
            return I18n.tr("Available");
        if (AudioService.isSilent(node))
            return I18n.tr("Muted");
        return presentation?.playing ? I18n.tr("Playing", "Audio output currently playing media") : I18n.tr("Active");
    }

    function togglePanel(panelId, opener) {
        panelOpener = opener ?? null;
        panel = panel === panelId ? "" : panelId;
    }

    function showPanel(panelId) {
        panel = panelId;
    }

    function revealVolume() {
        if (mediaChrome.item?.inlineVolume)
            return;
        showPanel("volume");
    }

    function restoreLyrics() {
        if (!live || !lyricsEnabled || streamFocused || !CacheData.mediaLyricsOpen)
            return;
        if (lyricsOpen)
            return;
        lyricsRestoring = true;
        lyricsOpen = true;
        lyricsRestoring = false;
    }

    // A plain Item's activeFocus stays false while a child holds focus.
    function ownsFocus() {
        for (let item = Window.activeFocusItem; item; item = item.parent) {
            if (item === root)
                return true;
        }
        return false;
    }

    function toggleLyrics(opener) {
        if (!lyricsEnabled || streamFocused)
            return;
        lyricsOpener = opener ?? null;
        lyricsOpen = !lyricsOpen;
        CacheData.set("mediaLyricsOpen", lyricsOpen);
        lyricsFocusTimer.stop();
    }

    function getVolumeIcon() {
        if (!volumeAvailable)
            return "volume_off";
        if (useStreamVolume)
            return AudioService.volumeIconName(volumeStream);
        if (usePlayerVolume)
            return volumeMuted ? "music_off" : "music_note";
        return AudioService.sinkVolumeIconName;
    }

    function savedVolumeFor(key) {
        if (!key)
            return 0;
        return previousVolumes[key] ?? 0;
    }

    function saveVolumeFor(key, vol) {
        if (!key || !(vol > 0))
            return;
        const next = Object.assign({}, previousVolumes);
        next[key] = vol;
        previousVolumes = next;
    }

    function pruneSavedVolumes(entries) {
        const keys = Object.keys(previousVolumes || {});
        if (keys.length === 0)
            return;
        const valid = {};
        for (let i = 0; i < (entries || []).length; i++) {
            const k = entries[i]?.key;
            if (k && previousVolumes[k] > 0)
                valid[k] = previousVolumes[k];
        }
        if (Object.keys(valid).length !== keys.length)
            previousVolumes = valid;
    }

    function clearPendingVolume() {
        pendingVolume = -1;
        pendingVolumeTimer.stop();
    }

    function setVolume(ratio) {
        if (!volumeAvailable)
            return;
        const clamped = Math.min(maxVolumePercent / 100, Math.max(0, ratio));
        SessionData.suppressOSDTemporarily();
        if (useStreamVolume) {
            AudioService.setNodeVolume(volumeStream, clamped);
            if (clamped > 0 && volumeStream.audio)
                volumeStream.audio.muted = false;
            return;
        }
        if (usePlayerVolume) {
            pendingVolume = clamped;
            pendingVolumeTimer.restart();
            activePlayer.volume = clamped;
            if (clamped > 0 && activePairedStream?.audio) {
                activePairedStream.audio.muted = false;
                if (AudioService.getNodeVolume(activePairedStream) <= 0)
                    AudioService.setNodeVolume(activePairedStream, 1.0);
            }
            return;
        }
        const audio = AudioService.sink?.audio;
        if (!audio)
            return;
        AudioService.setNodeVolume(AudioService.sink, clamped);
        if (clamped > 0)
            audio.muted = false;
    }

    function adjustVolume(step) {
        setVolume((Math.round(currentVolume * 100) + step) / 100);
    }

    function toggleMute() {
        if (!volumeAvailable)
            return;
        if (useStreamVolume) {
            if (!volumeStream?.audio)
                return;
            SessionData.suppressOSDTemporarily();
            if (currentVolume === 0) {
                const saved = savedVolumeFor(activeSourceKey);
                setVolume(saved > 0 ? saved : 0.5);
                return;
            }
            if (!volumeStream.audio.muted && currentVolume > 0)
                saveVolumeFor(activeSourceKey, currentVolume);
            volumeStream.audio.muted = !volumeStream.audio.muted;
            return;
        }
        if (!usePlayerVolume) {
            SessionData.suppressOSDTemporarily();
            AudioService.sink.audio.muted = !AudioService.sink.audio.muted;
            return;
        }
        if (pairedStreamSilent && currentVolume > 0) {
            SessionData.suppressOSDTemporarily();
            activePairedStream.audio.muted = false;
            if (AudioService.getNodeVolume(activePairedStream) <= 0)
                AudioService.setNodeVolume(activePairedStream, 1.0);
            return;
        }
        if (currentVolume > 0) {
            saveVolumeFor(activeSourceKey, currentVolume);
            setVolume(0);
            return;
        }
        const saved = savedVolumeFor(activeSourceKey);
        setVolume(saved > 0 ? saved : 0.5);
    }

    function handleKeyEvent(event) {
        if (event.key === Qt.Key_F6)
            return cycleFocus(!!(event.modifiers & Qt.ShiftModifier));
        if (event.key === Qt.Key_Escape) {
            if (panel === "")
                return false;
            const panelId = panel;
            panel = "";
            mediaChrome.item?.focusPanelButton(panelId);
            return true;
        }
        if (panel !== "") {
            if (panel === "volume" && volumeAvailable) {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_K)
                    adjustVolume(AudioService.wheelVolumeStep);
                else if (event.key === Qt.Key_Down || event.key === Qt.Key_J)
                    adjustVolume(-AudioService.wheelVolumeStep);
            }
            return true;
        }
        if (!activePlayer && !streamFocused)
            return false;

        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            if (streamFocused || !activePlayer?.canSeek || stableLength <= 0)
                return false;
            noteSeek();
            const targetPosition = (event.key - Qt.Key_0) * 0.1 * stableLength;
            activePlayer.position = Math.max(0.1, Math.min(targetPosition, stableLength * 0.99));
            return true;
        }

        switch (event.key) {
        case Qt.Key_Left:
        case Qt.Key_H:
            if (streamFocused || !activePlayer?.canSeek)
                return false;
            noteSeek();
            activePlayer.position = Math.max(0.1, activePlayer.position - 5);
            return true;
        case Qt.Key_Right:
        case Qt.Key_L:
            if (streamFocused || !activePlayer?.canSeek || stableLength <= 0)
                return false;
            noteSeek();
            activePlayer.position = Math.max(0.1, Math.min(stableLength - 1, activePlayer.position + 5));
            return true;
        case Qt.Key_Up:
        case Qt.Key_K:
            if (!volumeAvailable)
                return false;
            adjustVolume(AudioService.wheelVolumeStep);
            revealVolume();
            return true;
        case Qt.Key_Down:
        case Qt.Key_J:
            if (!volumeAvailable)
                return false;
            adjustVolume(-AudioService.wheelVolumeStep);
            revealVolume();
            return true;
        case Qt.Key_Space:
            if (streamFocused) {
                if (!volumeAvailable)
                    return false;
                toggleMute();
                return true;
            }
            if (!activePlayer?.canTogglePlaying)
                return false;
            SessionData.suppressOSDTemporarily();
            activePlayer.togglePlaying();
            return true;
        case Qt.Key_M:
            if (!volumeAvailable)
                return false;
            toggleMute();
            revealVolume();
            return true;
        }
        return false;
    }

    Loader {
        id: mediaChrome
        anchors.fill: parent
        active: !root.idle
        sourceComponent: root.playerStyle === "material" ? materialChrome : bentoChrome
    }

    Loader {
        anchors.fill: parent
        active: root.idle
        sourceComponent: MediaEmptyState {}
    }

    Component {
        id: bentoChrome
        BentoChrome {
            player: root
        }
    }

    Component {
        id: materialChrome
        MaterialChrome {
            player: root
        }
    }
}
