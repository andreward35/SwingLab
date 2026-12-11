import Foundation
import CoreGraphics
import ImageIO
import CreateML

// Feasibility test: can Apple's Create ML train a clubhead detector on GitHub's Mac?
// Draws dummy pictures (noisy background, a body-like blob, a thin "shaft" with a small
// "clubhead" on the end, plus distracting lines), trains a detector on them, and reports
// how long it took and how well it did. Real training will swap in labelled swing frames.
//
// usage: train <work folder> <image count> <iterations> <algorithm: transfer|full>

let arguments = CommandLine.arguments
let work = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "/tmp/train")
let imageCount = arguments.count > 2 ? Int(arguments[2]) ?? 240 : 240
let iterations = arguments.count > 3 ? Int(arguments[3]) ?? 300 : 300
let useTransfer = arguments.count > 4 ? arguments[4] != "full" : true

var seed: UInt64 = 42
func random() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(seed >> 11) / Double(1 << 53)
}

let size = 416
func makeImage() -> (CGImage, [String: Any])? {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let s = CGFloat(size)
    // Background: sky over grass with speckle.
    context.setFillColor(red: 0.5 + 0.3 * random(), green: 0.6 + 0.3 * random(), blue: 0.8 + 0.2 * random(), alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: s, height: s))
    let horizon = s * CGFloat(0.3 + 0.3 * random())
    context.setFillColor(red: 0.15 + 0.2 * random(), green: 0.4 + 0.3 * random(), blue: 0.15 + 0.2 * random(), alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: s, height: horizon))
    for _ in 0..<300 {
        let g = CGFloat(random())
        context.setFillColor(red: g, green: g, blue: g, alpha: 0.15)
        context.fill(CGRect(x: s * CGFloat(random()), y: s * CGFloat(random()), width: 3, height: 3))
    }
    // Distracting lines (fence posts, mat edges, another club).
    for _ in 0..<Int(2 + 4 * random()) {
        let g = CGFloat(0.2 + 0.7 * random())
        context.setStrokeColor(red: g, green: g, blue: g, alpha: 1)
        context.setLineWidth(CGFloat(1 + 3 * random()))
        context.move(to: CGPoint(x: s * CGFloat(random()), y: s * CGFloat(random())))
        context.addLine(to: CGPoint(x: s * CGFloat(random()), y: s * CGFloat(random())))
        context.strokePath()
    }
    // Body blob and hands.
    let body = CGPoint(x: s * CGFloat(0.35 + 0.3 * random()), y: s * CGFloat(0.4 + 0.2 * random()))
    context.setFillColor(red: CGFloat(random()), green: CGFloat(random()), blue: CGFloat(random()), alpha: 1)
    context.fillEllipse(in: CGRect(x: body.x - 28, y: body.y - 70, width: 56, height: 140))
    let hands = CGPoint(x: body.x + CGFloat(-40 + 80 * random()), y: body.y + CGFloat(-50 + 100 * random()))
    // Shaft and clubhead.
    let angle = 2 * Double.pi * random()
    let length = CGFloat(70 + 70 * random())
    var head = CGPoint(x: hands.x + length * CGFloat(cos(angle)), y: hands.y + length * CGFloat(sin(angle)))
    head.x = min(max(head.x, 14), s - 14)
    head.y = min(max(head.y, 14), s - 14)
    let shaftGrey = CGFloat(0.55 + 0.4 * random())
    context.setStrokeColor(red: shaftGrey, green: shaftGrey, blue: shaftGrey, alpha: 1)
    context.setLineWidth(2)
    context.move(to: hands)
    context.addLine(to: head)
    context.strokePath()
    let headGrey = CGFloat(random() < 0.5 ? 0.1 + 0.2 * random() : 0.8 + 0.2 * random())
    context.setFillColor(red: headGrey, green: headGrey, blue: headGrey, alpha: 1)
    let headSize = CGFloat(11 + 7 * random())
    context.fillEllipse(in: CGRect(x: head.x - headSize / 2, y: head.y - headSize / 2, width: headSize, height: headSize * 0.8))

    guard let image = context.makeImage() else { return nil }
    // Annotation: box centre in pixels from the TOP-left (CoreGraphics counts from the bottom).
    let annotation: [String: Any] = [
        "label": "clubhead",
        "coordinates": ["x": Double(head.x), "y": Double(s - head.y), "width": 26.0, "height": 26.0]
    ]
    return (image, annotation)
}

func writeSet(_ folder: URL, count: Int) throws -> URL {
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var entries: [[String: Any]] = []
    for k in 0..<count {
        guard let (image, annotation) = makeImage() else { continue }
        let name = String(format: "img%04d.jpg", k)
        if let destination = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL, "public.jpeg" as CFString, 1, nil) {
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(destination)
        }
        entries.append(["image": name, "annotations": [annotation]])
    }
    let annotationFile = folder.appendingPathComponent("annotations.json")
    try JSONSerialization.data(withJSONObject: entries, options: [.prettyPrinted]).write(to: annotationFile)
    return annotationFile
}

let trainFolder = work.appendingPathComponent("train")
let testFolder = work.appendingPathComponent("test")
let trainAnnotations = try writeSet(trainFolder, count: imageCount)
let testAnnotations = try writeSet(testFolder, count: 60)
print("Made \(imageCount) training pictures and 60 test pictures, \(size)×\(size)")

var parameters = MLObjectDetector.ModelParameters()
parameters.maxIterations = iterations
parameters.batchSize = 16
if useTransfer {
    parameters.algorithm = .transferLearning(.objectPrint(revision: 1))
}
print("Algorithm: \(useTransfer ? "transfer learning" : "full network"), \(iterations) iterations")

let annotationType = MLObjectDetector.AnnotationType.boundingBox(units: .pixel, origin: .topLeft, anchor: .center)
let started = Date()
let detector = try MLObjectDetector(
    trainingData: .directoryWithImages(at: trainFolder, annotationFile: trainAnnotations),
    parameters: parameters,
    annotationType: annotationType)
let minutes = Date().timeIntervalSince(started) / 60
print(String(format: "TRAINING FINISHED in %.1f minutes", minutes))
print("Training metrics: \(detector.trainingMetrics)")
print("Validation metrics: \(detector.validationMetrics)")

let evaluation = detector.evaluation(on: .directoryWithImages(at: testFolder, annotationFile: testAnnotations))
print("Test metrics on 60 unseen pictures: \(evaluation)")

let modelURL = work.appendingPathComponent("ClubheadDetector.mlmodel")
try detector.write(to: modelURL)
let bytes = (try? FileManager.default.attributesOfItem(atPath: modelURL.path)[.size] as? Int) ?? 0
print(String(format: "Model saved: %.1f MB", Double(bytes) / 1_000_000))

// Now run the saved model through the app's own detector code (ClubDetector.swift) on the test
// pictures and compare with where the clubhead was actually drawn. This checks the loading,
// the Vision call and the coordinate conversion the app will rely on.
let appDetector = try await ClubDetector.load(modelAt: modelURL)
let testEntries = (try JSONSerialization.jsonObject(with: Data(contentsOf: testAnnotations)) as? [[String: Any]]) ?? []
var errors: [Double] = []
var missed = 0
for entry in testEntries {
    guard let name = entry["image"] as? String,
          let annotations = entry["annotations"] as? [[String: Any]],
          let coordinates = annotations.first?["coordinates"] as? [String: Double],
          let tx = coordinates["x"], let ty = coordinates["y"],
          let source = CGImageSourceCreateWithURL(testFolder.appendingPathComponent(name) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
    guard let best = appDetector.detect(in: image).max(by: { $0.confidence < $1.confidence }) else { missed += 1; continue }
    let dx = best.x * Double(size) - tx
    let dy = best.y * Double(size) - ty
    errors.append((dx * dx + dy * dy).squareRoot())
}
errors.sort()
let within = errors.filter { $0 <= 13 }.count
print("APP DETECTOR CHECK on \(testEntries.count) test pictures: found a clubhead in \(errors.count), missed \(missed)")
if !errors.isEmpty {
    print(String(format: "Distance from the true clubhead: median %.1f px, worst %.1f px; %d within the 26 px box",
                 errors[errors.count / 2], errors.last ?? 0, within))
}
