import SwiftUI

// This fork does not load commercial promotional content from the upstream service.
struct DockDoorProBanner: View {
    var body: some View { EmptyView() }
}

struct DockDoorProIcon: View {
    var size: CGFloat = 48

    var body: some View {
        Image(systemName: "rectangle.stack")
            .font(.system(size: size / 2, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: size, height: size)
    }
}
