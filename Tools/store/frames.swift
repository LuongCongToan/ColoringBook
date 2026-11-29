// Usage: frames <video> <out-prefix> <count> — evenly spaced stills, plus duration/size.
import AVFoundation
import AppKit
let a = CommandLine.arguments
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let sema = DispatchSemaphore(value: 0)
Task {
  do {
    let d = try await asset.load(.duration).seconds
    let t = try await asset.loadTracks(withMediaType: .video).first!
    let size = try await t.load(.naturalSize); let fps = try await t.load(.nominalFrameRate)
    let audio = try await asset.loadTracks(withMediaType: .audio).count
    print("duration \(d) size \(size) fps \(fps) audio \(audio)")
    let gen = AVAssetImageGenerator(asset: asset); gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600); gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
    let n = Int(a[3])!
    for i in 0..<n {
        let time = CMTime(seconds: d * (Double(i) + 0.5) / Double(n), preferredTimescale: 600)
        let img = try gen.copyCGImage(at: time, actualTime: nil)
        let rep = NSBitmapImageRep(cgImage: img)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(a[2])-\(i).png"))
    }
  } catch { print("error", error) }
    sema.signal()
}
sema.wait()
