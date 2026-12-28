import AVFoundation

/// Plays a card's sounds one after another.
@MainActor
final class AudioPlayer: ObservableObject {
    private var player: AVQueuePlayer?

    func play(_ files: [String], in folder: URL) {
        let items = files.filter { !$0.isEmpty }.map { AVPlayerItem(url: folder.appending(path: $0)) }
        guard !items.isEmpty else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        #endif
        player = AVQueuePlayer(items: items)
        player?.play()
    }

    func stop() {
        player?.pause()
        player = nil
    }
}
