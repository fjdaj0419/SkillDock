import Foundation
import DockCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(ucrt)
import ucrt
#endif

do {
    try CommandLineTool().run()
} catch {
    FileHandle.standardError.write(Data("SkillDock · \(error.localizedDescription)\n".utf8))
    exit(1)
}
