import SwiftUI

struct SignInBanner<Action: View>: View {
    let image: String
    let title: String
    let message: LocalizedStringKey
    @ViewBuilder let action: () -> Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                logo
                prompt(alignment: .leading)
                    .frame(minWidth: 260, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
                action().fixedSize()
            }
            VStack(spacing: 16) {
                logo
                prompt(alignment: .center)
                    .multilineTextAlignment(.center)
                action()
            }
        }
        .padding(24)
        .frame(maxWidth: 800)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .background {
            Image(image)
                .resizable()
                .scaledToFit()
                .frame(width: 160, height: 100)
                .foregroundStyle(.indigo)
                .blur(radius: 42)
                .opacity(0.35)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var logo: some View {
        Image(image)
            .resizable()
            .scaledToFit()
            .frame(width: 56, height: 56)
            .foregroundStyle(.primary)
            .accessibilityHidden(true)
    }

    private func prompt(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            Text(title).font(.title3.bold())
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct GoogleLoginButton: UIViewRepresentable {
    let authorization: PlayAuthorization

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.addAction(UIAction { [weak button] _ in
            guard var presenter = button?.window?.rootViewController else { return }
            while let next = presenter.presentedViewController { presenter = next }
            Task { await authorization.signIn(from: presenter) }
        }, for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let dark = context.environment.colorScheme == .dark
        var config = UIButton.Configuration.plain()
        config.title = String(localized: "Sign in with Google")
        config.image = UIImage(named: "GoogleSignInMark")
        config.imagePadding = 12
        config.contentInsets = .init(top: 12, leading: 16, bottom: 12, trailing: 16)
        config.cornerStyle = .capsule
        config.baseForegroundColor = dark ? .init(white: 0.89, alpha: 1) : .init(white: 0.12, alpha: 1)
        config.background.backgroundColor = dark ? .init(white: 0.075, alpha: 1) : .white
        config.background.strokeColor = .init(white: dark ? 0.56 : 0.46, alpha: 1)
        config.background.strokeWidth = 1
        config.titleTextAttributesTransformer = .init { attributes in
            var result = attributes
            result.font = UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16, weight: .medium))
            return result
        }
        button.configuration = config
        button.isEnabled = context.environment.isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIButton, context: Context) -> CGSize? {
        let size = uiView.sizeThatFits(.init(width: proposal.width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        return CGSize(width: min(proposal.width ?? size.width, size.width), height: max(44, size.height))
    }
}
