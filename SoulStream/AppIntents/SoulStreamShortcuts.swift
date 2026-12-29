import AppIntents

struct SoulStreamShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlaySoulStreamMusicIntent(), phrases: [
            "Play \(\.$music) in \(.applicationName)",
            "Play music in \(.applicationName)"
        ], shortTitle: "Play Music", systemImageName: "play.fill")
        AppShortcut(intent: PlaySoulStreamMoodIntent(), phrases: [
            "Play \(\.$mood) mood in \(.applicationName)",
            "Play a mood in \(.applicationName)"
        ], shortTitle: "Play a Mood", systemImageName: "moon.stars")
        AppShortcut(intent: SoulStreamSmartShuffleIntent(), phrases: [
            "Smart Shuffle in \(.applicationName)"
        ], shortTitle: "Smart Shuffle", systemImageName: "shuffle")
        AppShortcut(intent: ResumeSoulStreamIntent(), phrases: [
            "Resume playback in \(.applicationName)"
        ], shortTitle: "Resume Playback", systemImageName: "play.circle")
        AppShortcut(intent: PauseSoulStreamIntent(), phrases: [
            "Pause playback in \(.applicationName)"
        ], shortTitle: "Pause Playback", systemImageName: "pause.circle")
        AppShortcut(intent: NextSoulStreamTrackIntent(), phrases: [
            "Next track in \(.applicationName)"
        ], shortTitle: "Next Track", systemImageName: "forward.end")
        AppShortcut(intent: PreviousSoulStreamTrackIntent(), phrases: [
            "Previous track in \(.applicationName)"
        ], shortTitle: "Previous Track", systemImageName: "backward.end")
    }
}
