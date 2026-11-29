// cut <out.mp4> <fade seconds> <part>...: one App Preview from clips of the
// same size, joined with cross-dissolves, 30 fps, silent audio. A part is
// `file:start:end[:speed]`; pieces joined by `+` play back to back with no
// dissolve (`a.mp4:0:2+a.mp4:2:6:2.5` plays 2–6 s at 2.5× speed).
import AVFoundation
let a = CommandLine.arguments
let out = URL(fileURLWithPath: a[1]); let fade = CMTime(seconds: Double(a[2])!, preferredTimescale: 600)
struct Piece { let asset: AVURLAsset; let range: CMTimeRange; let speed: Double }
struct Clip { let pieces: [Piece] }
let sema = DispatchSemaphore(value: 0)
Task {
  do {
    var clips: [Clip] = []
    for spec in a.dropFirst(3) {
        clips.append(Clip(pieces: spec.split(separator: "+").map { part in
            let p = part.split(separator: ":").map(String.init)
            let s = CMTime(seconds: Double(p[1])!, preferredTimescale: 600), e = CMTime(seconds: Double(p[2])!, preferredTimescale: 600)
            return Piece(asset: AVURLAsset(url: URL(fileURLWithPath: p[0])), range: CMTimeRange(start: s, end: e),
                         speed: p.count > 3 ? Double(p[3])! : 1)
        }))
    }
    let comp = AVMutableComposition()
    let tracks = [comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!,
                  comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!]
    let audio = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
    var at = CMTime.zero; var starts: [CMTime] = []
    var size = CGSize.zero
    var audioAt = CMTime.zero
    for (i, c) in clips.enumerated() {
        starts.append(at)
        var t = at
        for piece in c.pieces {
            let v = try await piece.asset.loadTracks(withMediaType: .video).first!
            size = try await v.load(.naturalSize)
            try tracks[i % 2].insertTimeRange(piece.range, of: v, at: t)
            var length = piece.range.duration
            if piece.speed != 1 {
                length = CMTimeMultiplyByFloat64(piece.range.duration, multiplier: 1 / piece.speed)
                tracks[i % 2].scaleTimeRange(CMTimeRange(start: t, duration: piece.range.duration), toDuration: length)
            }
            t = t + length
        }
        let duration = t - at
        // The audio is silence: fill the timeline from any clip's track.
        if let au = try await c.pieces[0].asset.loadTracks(withMediaType: .audio).first {
            let end = i == clips.count - 1 ? t : t - fade
            var cursor = audioAt
            while cursor < end {
                let len = CMTimeMinimum(end - cursor, CMTime(seconds: 5, preferredTimescale: 600))
                try audio.insertTimeRange(CMTimeRange(start: .zero, duration: len), of: au, at: cursor)
                cursor = cursor + len
            }
            audioAt = end
        }
        at = at + duration - fade
    }
    let total = at + fade
    // One instruction per stretch: a clip alone, or two clips dissolving.
    var instructions: [AVMutableVideoCompositionInstruction] = []
    for i in clips.indices {
        let s = starts[i] + (i == 0 ? .zero : fade)
        let e = i == clips.count - 1 ? total : starts[i + 1]
        let solo = AVMutableVideoCompositionInstruction(); solo.timeRange = CMTimeRange(start: s, end: e)
        solo.layerInstructions = [AVMutableVideoCompositionLayerInstruction(assetTrack: tracks[i % 2])]
        instructions.append(solo)
        if i < clips.count - 1 {
            let mix = AVMutableVideoCompositionInstruction(); let r = CMTimeRange(start: e, duration: fade); mix.timeRange = r
            let from = AVMutableVideoCompositionLayerInstruction(assetTrack: tracks[i % 2])
            from.setOpacityRamp(fromStartOpacity: 1, toEndOpacity: 0, timeRange: r)
            // A small push-in on the outgoing clip makes the dissolve feel like a move.
            let scale = CGAffineTransform(translationX: size.width / 2, y: size.height / 2).scaledBy(x: 1.06, y: 1.06).translatedBy(x: -size.width / 2, y: -size.height / 2)
            from.setTransformRamp(fromStart: .identity, toEnd: scale, timeRange: r)
            let to = AVMutableVideoCompositionLayerInstruction(assetTrack: tracks[(i + 1) % 2])
            mix.layerInstructions = [from, to]
            instructions.append(mix)
        }
    }
    let vc = AVMutableVideoComposition()
    vc.renderSize = size; vc.frameDuration = CMTime(value: 1, timescale: 30); vc.instructions = instructions
    try? FileManager.default.removeItem(at: out)
    let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)!
    ex.videoComposition = vc
    try await ex.export(to: out, as: .mp4)
    print("ok", total.seconds, size)
  } catch { print("error", error) }
  sema.signal()
}
sema.wait()
