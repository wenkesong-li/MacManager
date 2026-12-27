import CoreML
import Foundation

// Compile the pinned local packages at build time. No model download, Python
// runtime or conversion tools are needed on a user's Mac.
let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let files = FileManager.default
try files.createDirectory(at: destination, withIntermediateDirectories: true)
for name in ["pp_ocrv5_det_960", "pp_ocrv5_rec_48x320"] {
    let package = source.appendingPathComponent(name + ".mlpackage")
    let compiled = try MLModel.compileModel(at: package)
    defer { try? files.removeItem(at: compiled) }
    try files.copyItem(at: compiled, to: destination.appendingPathComponent(name + ".mlmodelc"))
}
for name in ["ppocrv5_dict.txt", "LICENSE", "NOTICE"] {
    try files.copyItem(at: source.appendingPathComponent(name), to: destination.appendingPathComponent(name))
}
