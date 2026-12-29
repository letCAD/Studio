import StudioCore
import StudioEditing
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

// the same with a DeleteRequest and a DeleteAnswer
func delete() -> Never {
    guard let asked = try? JSONDecoder().decode(DeleteRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(deletePart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}

// a DeleteRequest too, for a ReferenceAnswer
func reference() -> Never {
    guard let asked = try? JSONDecoder().decode(DeleteRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(referencePart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}

// the same with a MoveRequest and a MoveAnswer
func move() -> Never {
    guard let asked = try? JSONDecoder().decode(MoveRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(movePart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}

// the same with an OutlineRequest and an OutlineAnswer
func outline() -> Never {
    guard let asked = try? JSONDecoder().decode(OutlineRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(readOutline(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}

// the same with a CopyRequest and a CopyAnswer
func copy() -> Never {
    guard let asked = try? JSONDecoder().decode(CopyRequest.self, from: FileHandle.standardInput.readDataToEndOfFile()),
          let answer = try? JSONEncoder().encode(copyPart(asked)) else { exit(1) }
    FileHandle.standardOutput.write(answer)
    exit(0)
}
