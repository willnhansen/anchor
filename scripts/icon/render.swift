import SwiftUI
import AppKit

struct Icon: View {
    var body: some View {
        ZStack {
            Color(red: 0x05/255, green: 0x0d/255, blue: 0x36/255)
            AnchorShape()
                .stroke(Color(red: 0xf7/255, green: 0xf5/255, blue: 0xef/255),
                        style: StrokeStyle(lineWidth: 1024 * 0.055, lineCap: .round, lineJoin: .round))
                .padding(1024 * 0.2)
        }
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func save() {
    let r = ImageRenderer(content: Icon())
    r.scale = 1
    guard let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else { fatalError("render") }
    try! png.write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"))
}
@main struct Main { @MainActor static func main() { save() } }
