import Foundation
import DockCore

do {
    try CommandLineTool().run()
} catch {
    FileHandle.standardError.write(Data("SkillDock · \(error.localizedDescription)\n".utf8))
    exit(1)
}
