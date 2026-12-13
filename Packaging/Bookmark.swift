import Foundation
let path = URL(fileURLWithPath: CommandLine.arguments[1])
let data = try path.bookmarkData(options: [.suitableForBookmarkFile], includingResourceValuesForKeys: nil, relativeTo: nil)
FileHandle.standardOutput.write(data)
