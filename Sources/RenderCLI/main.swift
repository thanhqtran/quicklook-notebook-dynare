import Foundation
// Test tool: render-page <resources dir> <input file> <output.html>
let a = CommandLine.arguments
guard a.count == 4 else { print("usage: render-page <resources> <input> <output.html>"); exit(2) }
let html = try PageBuilder.build(fileURL: URL(fileURLWithPath: a[2]), resources: URL(fileURLWithPath: a[1]))
try html.write(toFile: a[3], atomically: true, encoding: .utf8)
print("wrote \(a[3]) (\(html.utf8.count) bytes)")
