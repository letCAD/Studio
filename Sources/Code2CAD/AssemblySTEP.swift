import Foundation
import OCCTSwift

// One STEP of the whole model, for CAD apps: every part an instance named after it and coloured as the viewer paints it,
// the bought parts in a "reference" sub-assembly. The parts are already where they belong, so every instance sits at
// the origin. It is in millimetres like the part STEPs: OCCT writes a document with no unit of its own in millimetres,
// which the tests read back. OCCTSwift 4.0.2's document writer only writes AP214; it has no setting for AP242
struct AssemblyItem {
    let name: String
    let shape: Shape
    let color: Int  // 0xRRGGBB
}

func writeAssemblySTEP(title: String, parts: [AssemblyItem], references: [AssemblyItem], to url: URL) throws {
    guard let doc = Document.create() else { throw BuildError("could not start the assembly STEP") }
    func assembly(_ name: String) throws -> Int64 {
        let label = doc.newShapeLabel()
        guard label >= 0 else { throw BuildError("could not start the \(name) assembly in the assembly STEP") }
        doc.node(at: label)?.setName(name)
        return label
    }
    // the part is the product CAD lists, the instance is its one use in the assembly; both carry the name
    func add(_ item: AssemblyItem, to parent: Int64) throws {
        let label = doc.addShape(item.shape, makeAssembly: false)
        guard label >= 0 else { throw BuildError("could not add \(item.name) to the assembly STEP") }
        doc.node(at: label)?.setName(item.name)
        // OpenCascade takes linear colours, and writes them as the sRGB that CAD apps read
        doc.node(at: label)?.setColor(Color(red255: item.color >> 16 & 0xff, green255: item.color >> 8 & 0xff, blue255: item.color & 0xff).linearRGB)
        let instance = doc.addComponent(assemblyLabelId: parent, shapeLabelId: label)
        guard instance >= 0 else { throw BuildError("could not place \(item.name) in the assembly STEP") }
        doc.node(at: instance)?.setName(item.name)
    }
    let root = try assembly(title)
    for item in parts { try add(item, to: root) }
    if !references.isEmpty {
        let bought = try assembly("reference")
        for item in references { try add(item, to: bought) }
        let instance = doc.addComponent(assemblyLabelId: root, shapeLabelId: bought)
        guard instance >= 0 else { throw BuildError("could not place the references in the assembly STEP") }
        doc.node(at: instance)?.setName("reference")  // else CAD lists it as "=>[0:1:1:4]"
    }
    doc.updateAssemblies()
    try doc.write(to: url)
}

// One part as a STEP. `Exporter.writeSTEP(shape:to:name:)` adds a number to the name, counting up while the program runs:
// `lid` became the product `lid 2`. A document writes the name as it is
func writePartSTEP(_ shape: Shape, name: String, to url: URL) throws {
    guard let doc = Document.create() else { throw BuildError("could not start the STEP of \(name)") }
    let label = doc.addShape(shape, makeAssembly: false)
    guard label >= 0 else { throw BuildError("could not add \(name) to its STEP") }
    doc.node(at: label)?.setName(name)
    try doc.write(to: url)
}
