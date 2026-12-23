import QtQuick
import QtTest
import "../../Modules/DDash/Media/MediaSources.js" as MediaSources

TestCase {
    name: "MediaSources"

    function test_nonAsciiTitlesKeepSiblingStreamsSeparateInQv4() {
        const players = [{
            key: "zen",
            identity: "Mozilla zen",
            desktopEntry: "zen",
            title: "アイドル",
            url: "https://www.youtube.com/watch?v=2"
        }];
        const streams = [{
            key: "641",
            appName: "Zen",
            binary: "zen-bin",
            mediaName: "夜に駆ける - YouTube"
        }];
        const built = MediaSources.buildSources(players, streams, "mpris:zen");
        compare(built.length, 2);
        compare(MediaSources.sourceSignature(built[1]), "zen::title::夜に駆ける");
        compare(MediaSources.isGenericMediaName("---", "Zen", "zen-bin", "Mozilla zen", "zen"), true);
    }

    function test_prototypeKeysPlaybackStreamAndZeroIndexFallbackInQv4() {
        const proto = MediaSources.buildSources([{
            key: "p1",
            identity: "Constructor",
            desktopEntry: "constructor",
            title: "",
            url: ""
        }], [{
            key: "77",
            appName: "Constructor",
            appId: "org.example.Constructor",
            binary: "constructor",
            mediaName: "Playback Stream"
        }], "mpris:p1");
        compare(proto.length, 1);
        compare(proto[0].chipLabel, "Constructor");

        const unnamed = MediaSources.buildSources([
            { key: "", identity: "AppA", desktopEntry: "appa", title: "Song A", url: "" },
            { key: "", identity: "AppB", desktopEntry: "appb", title: "Song B", url: "" }
        ], [], "");
        compare(unnamed[0].key, "mpris:0");
        compare(unnamed[1].key, "mpris:1");
    }

    function test_layoutSourceStripSlimIconsAndOverflowDotButtonInQv4() {
        const metrics = {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 161
        };
        const preLayout = MediaSources.layoutSourceStrip(5, 2, 0, metrics, 0);
        compare(preLayout.slots.length, 5);
        compare(preLayout.slots[2].tier, "active");
        compare(preLayout.showOverflow, false);

        const fitTwo = MediaSources.layoutSourceStrip(2, 0, 230, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            minLabeledWidth: 80,
            maxLabeledWidth: 140,
            maxActiveWidth: 112
        }, 0);
        compare(fitTwo.showOverflow, false);
        compare(fitTwo.slots[1].tier, "labeled");
        compare(fitTwo.slots[1].targetWidth, 112);

        const bentoThree = MediaSources.layoutSourceStrip(3, 1, 350, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 161
        }, 0);
        compare(bentoThree.showOverflow, false);
        compare(bentoThree.slots[0].tier, "labeled");
        compare(bentoThree.slots[1].tier, "active");
        compare(bentoThree.slots[2].tier, "labeled");
        compare(bentoThree.slots[0].targetWidth, 115);
        compare(bentoThree.slots[1].targetWidth, 115);
        compare(bentoThree.slots[2].targetWidth, 115);
        verify(bentoThree.totalMaxWidth <= 350);

        const narrowTwo = MediaSources.layoutSourceStrip(2, 0, 210, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            minLabeledWidth: 80,
            maxLabeledWidth: 140,
            maxActiveWidth: 140
        }, 0);
        compare(narrowTwo.showOverflow, false);
        compare(narrowTwo.slots[0].targetWidth, 112);
        compare(narrowTwo.slots[1].tier, "labeled");
        compare(narrowTwo.slots[1].targetWidth, 96);
        verify(narrowTwo.totalMaxWidth <= 210);

        const bentoFourWide = MediaSources.layoutSourceStrip(4, 1, 385, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            minLabeledWidth: 80,
            maxLabeledWidth: 177,
            maxActiveWidth: 177
        }, 0);
        compare(bentoFourWide.showOverflow, false);
        compare(bentoFourWide.slots[1].targetWidth, 112);
        compare(bentoFourWide.slots[0].tier, "labeled");
        compare(bentoFourWide.slots[0].targetWidth, 89);
        compare(bentoFourWide.slots[2].tier, "labeled");
        compare(bentoFourWide.slots[2].targetWidth, 89);
        compare(bentoFourWide.slots[3].tier, "labeled");
        compare(bentoFourWide.slots[3].targetWidth, 89);
        verify(bentoFourWide.totalMaxWidth <= 385);

        const wideTwo = MediaSources.layoutSourceStrip(2, 0, 654, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 301
        }, 0);
        compare(wideTwo.showOverflow, false);
        compare(wideTwo.slots[0].targetWidth, 301);
        compare(wideTwo.slots[1].tier, "labeled");
        compare(wideTwo.slots[1].targetWidth, 301);

        const customTwo = MediaSources.layoutSourceStrip(2, 0, 182, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 70,
            minLabeledWidth: 90,
            maxActiveWidth: 120
        }, 0);
        compare(customTwo.showOverflow, false);
        compare(customTwo.slots[1].tier, "labeled");
        verify(customTwo.slots[0].targetWidth >= 90);
        verify(customTwo.slots[1].targetWidth >= 90);
        verify(customTwo.totalMaxWidth <= 182);

        const fitSix = MediaSources.layoutSourceStrip(6, 1, 350, metrics, 0);
        compare(fitSix.showOverflow, false);
        compare(fitSix.hiddenCount, 0);
        compare(fitSix.slots[0].tier, "full");
        compare(fitSix.slots[0].targetWidth, 32);

        const overflowEight = MediaSources.layoutSourceStrip(8, 7, 350, metrics, 0);
        verify(overflowEight.totalMaxWidth <= 350);
        compare(overflowEight.showOverflow, true);
        compare(overflowEight.overflowWidth, 36);
        compare(overflowEight.hiddenCount, 2);
        compare(overflowEight.slots[7].tier, "active");

        const tightMaterial = MediaSources.layoutSourceStrip(5, 2, 230, {
            gap: 2,
            fullWidth: 32,
            overflowWidth: 36,
            minActiveWidth: 112,
            comfortActiveWidth: 140,
            maxActiveWidth: 112
        }, 0);
        compare(tightMaterial.showOverflow, true);
        compare(tightMaterial.start, 2);
        compare(tightMaterial.end, 2);
        compare(tightMaterial.hiddenCount, 4);
    }

    function test_resolveSourceStatusMatchesDuxIconsInQv4() {
        const playing = MediaSources.resolveSourceStatus({
            kind: "mpris",
            playbackState: "playing",
            hasStreamAudio: true,
            streamMuted: false,
            streamVolume: 0.7,
            held: false,
            playerVolumeMuted: false
        });
        compare(playing.icon, "graphic_eq");
        compare(playing.live, true);
        compare(playing.cavaActive, true);

        const paused = MediaSources.resolveSourceStatus({
            kind: "mpris",
            playbackState: "paused",
            hasStreamAudio: false,
            streamMuted: false,
            streamVolume: 0,
            held: false,
            playerVolumeMuted: false
        });
        compare(paused.icon, "pause");
        compare(paused.live, false);

        const mutedStreamMpris = MediaSources.resolveSourceStatus({
            kind: "mpris",
            playbackState: "playing",
            hasStreamAudio: true,
            streamMuted: true,
            streamVolume: 0.7,
            held: false,
            playerVolumeMuted: false
        });
        compare(mutedStreamMpris.icon, "volume_off");
        compare(mutedStreamMpris.cavaActive, false);

        const lowStream = MediaSources.resolveSourceStatus({
            kind: "stream",
            playbackState: "stopped",
            hasStreamAudio: true,
            streamMuted: false,
            streamVolume: 0.2,
            held: false,
            playerVolumeMuted: false
        });
        compare(lowStream.icon, "volume_down");
        compare(lowStream.appFallbackIcon, "volume_down");
    }
}
