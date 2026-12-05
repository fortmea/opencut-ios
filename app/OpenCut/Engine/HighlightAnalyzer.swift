import AVFoundation
import CoreImage
import Vision

/// Measures sampled frames of a clip for the highlight reel, on the device: a Vision feature print per
/// frame (distance to the previous one = scene change and motion), Vision's aesthetics score when the
/// system offers it, the number of faces, and Core Image sharpness and brightness.
enum HighlightAnalyzer {
    /// Measures the source range `start..<end` of a video file. `progress` receives 0...1.
    static func measure(url: URL, start: Double, end: Double,
                        progress: @escaping @Sendable (Double) -> Void) async throws -> [FrameMeasure] {
        let times = Highlights.sampleTimes(start: start, end: end)
        guard !times.isEmpty else { return [] }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 360)
        let tolerance = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let context = CIContext()
        var aestheticsAvailable = true
        var previous: VNFeaturePrintObservation?
        var measures: [FrameMeasure] = []
        var done = 0
        for await result in generator.images(for: times.map { CMTime(seconds: $0, preferredTimescale: 600) }) {
            try Task.checkCancellation()
            let index = done
            done += 1
            progress(Double(done) / Double(times.count))
            guard let image = try? result.image else { continue }
            // Frames arrive in the order they were asked for.
            var measure = FrameMeasure(time: index < times.count ? times[index] : end)

            let handler = VNImageRequestHandler(cgImage: image)
            let featurePrint = VNGenerateImageFeaturePrintRequest()
            let faces = VNDetectFaceRectanglesRequest()
            try? handler.perform([featurePrint, faces])
            measure.faces = faces.results?.count ?? 0
            if let current = featurePrint.results?.first {
                if let previous {
                    var distance: Float = 0
                    if (try? current.computeDistance(&distance, to: previous)) != nil { measure.change = Double(distance) }
                }
                previous = current
            }
            if aestheticsAvailable {
                // Not every device or simulator runs this model: after one failure the reel uses sharpness instead.
                let aesthetics = VNCalculateImageAestheticsScoresRequest()
                do {
                    try handler.perform([aesthetics])
                    if let observation = aesthetics.results?.first {
                        measure.aesthetics = Double(observation.overallScore)
                        measure.isUtility = observation.isUtility
                    }
                } catch {
                    aestheticsAvailable = false
                }
            }
            let picture = CIImage(cgImage: image)
            measure.brightness = luminance(of: picture, context: context) ?? 0.5
            measure.sharpness = luminance(of: picture.applyingFilter("CIEdges", parameters: ["inputIntensity": 1.0]).cropped(to: picture.extent),
                                          context: context) ?? 0
            measures.append(measure)
        }
        guard !measures.isEmpty else { throw MediaError.unreadable }
        return measures
    }

    /// Mean luminance (0...1) of a picture.
    private static func luminance(of image: CIImage, context: CIContext) -> Double? {
        let extent = image.extent
        guard !extent.isEmpty, !extent.isInfinite else { return nil }
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: nil)
        return (0.299 * Double(pixel[0]) + 0.587 * Double(pixel[1]) + 0.114 * Double(pixel[2])) / 255
    }
}
