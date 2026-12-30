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
}
