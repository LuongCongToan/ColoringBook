// Usage: convert2 <in.mov> <out.mp4> <start> <duration> <width> <height>
// Constant 30 fps H.264 + silent stereo AAC: simctl records only changed
// frames, so each output frame repeats the latest source frame.
import AVFoundation
import CoreImage
import Foundation

let a = CommandLine.arguments
let input = URL(fileURLWithPath: a[1]), output = URL(fileURLWithPath: a[2])
let start = Double(a[3])!, duration = Double(a[4])!
let W = Int(a[5])!, H = Int(a[6])!
let fps = 30.0

let asset = AVURLAsset(url: input)
let track = asset.tracks(withMediaType: .video)[0]
let reader = try! AVAssetReader(asset: asset)
let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(out)
reader.startReading()

try? FileManager.default.removeItem(at: output)
let writer = try! AVAssetWriter(outputURL: output, fileType: .mp4)
let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                                      AVVideoExpectedSourceFrameRateKey: 30, AVVideoMaxKeyFrameIntervalKey: 30]])
vIn.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000])
writer.add(vIn); writer.add(aIn)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

// Silence, in 1024-frame stereo chunks.
let rate = 44100.0
var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                       mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
var fmt: CMAudioFormatDescription?
CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
let totalFrames = Int(duration * rate)
let total = Int(duration * fps)
let ci = CIContext()
func time(_ s: CMSampleBuffer?) -> Double { s.map { CMSampleBufferGetPresentationTimeStamp($0).seconds } ?? .infinity }

// Each input pulls on its own queue (Apple's pattern): the writer
// interleaves as it needs, so neither can wait on the other forever.
let group = DispatchGroup()
group.enter(); group.enter()
var current: CMSampleBuffer? = out.copyNextSampleBuffer()
var next: CMSampleBuffer? = out.copyNextSampleBuffer()
var i = 0
vIn.requestMediaDataWhenReady(on: DispatchQueue(label: "video")) {
    while vIn.isReadyForMoreMediaData {
        if i >= total { vIn.markAsFinished(); reader.cancelReading(); group.leave(); return }
        let t = start + Double(i) / fps
        while time(next) <= t { current = next; next = out.copyNextSampleBuffer() }
        if let cur = current, let src = CMSampleBufferGetImageBuffer(cur) {
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
            let img = CIImage(cvPixelBuffer: src)
            let scale = max(CGFloat(W) / img.extent.width, CGFloat(H) / img.extent.height)
            let scaled = img.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let x = (scaled.extent.width - CGFloat(W)) / 2, y = (scaled.extent.height - CGFloat(H)) / 2
            ci.render(scaled.transformed(by: CGAffineTransform(translationX: -x, y: -y)), to: pb!)
            adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        i += 1
    }
}
var written = 0
aIn.requestMediaDataWhenReady(on: DispatchQueue(label: "audio")) {
    while aIn.isReadyForMoreMediaData {
        if written >= totalFrames { aIn.markAsFinished(); group.leave(); return }
        let n = min(1024, totalFrames - written)
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 4, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: n * 4, flags: 0, blockBufferOut: &block)
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: n * 4)
        var sb: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!, sampleCount: n,
            presentationTimeStamp: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &sb)
        aIn.append(sb!)
        written += n
    }
}
group.wait()
let sema = DispatchSemaphore(value: 0)
writer.finishWriting { sema.signal() }
sema.wait()
print(writer.status == .completed ? "ok \(output.path)" : "error \(String(describing: writer.error))")
