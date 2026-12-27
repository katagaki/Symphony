import SwiftUI

struct SignInBanner<Action: View>: View {
    let image: String
    let title: String
    let message: LocalizedStringKey
    var error: String? = nil
    var showsToolbar = false
    @ViewBuilder let action: () -> Action

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(decorative: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                VStack(spacing: 8) {
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .foregroundStyle(Color.primary.opacity(0.72))
                }
                action()
                if let error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            .multilineTextAlignment(.center)
            .padding(28)
            .frame(maxWidth: 420)
            .glassEffect(.regular, in: .rect(cornerRadius: 32))
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(uiColor: .systemGroupedBackground))
        .toolbar(showsToolbar ? .visible : .hidden, for: .navigationBar)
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
