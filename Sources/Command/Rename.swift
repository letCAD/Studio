import Code2CADCore
import Code2CADEditing
import Foundation

// a RenameRequest on the input, a RenameAnswer on the output. No file is read or written here
func rename() -> Never {
    guard let asked = try? JSONDecoder().decode(RenameRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(renamePart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}

// the same with an AddRequest and an AddAnswer
func add() -> Never {
    guard let asked = try? JSONDecoder().decode(AddRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(addPart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}
