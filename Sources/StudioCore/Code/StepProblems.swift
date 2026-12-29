import Foundation

// Which of a build's problems and notes say that a step of the code couldn't be made as it is written, in letCAD's words:
// "Rounding 5.0 mm failed on 4 edges, left sharp". The others are about the whole model, or only good to know
public enum StepProblems {
    public static func of(_ said: [String]) -> [String] {
        said.filter { $0.contains(/\bfailed\b|could not be|no edge matches|\breduced to\b|not one valid solid|no flat face|no upright sides|no part was made|was nil/) }
    }
}
