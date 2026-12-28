import SwiftUI

struct SourceCodeLink: View {
    var body: some View {
        Link(destination: URL(string: "https://github.com/AtelierSuite/Forge")!) {
            Label("Shared.SourceCode", systemImage: "chevron.left.forwardslash.chevron.right")
        }
    }
}
