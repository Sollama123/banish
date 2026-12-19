import SwiftUI
import AppKit
import Combine
import BanishCore

// shortcut: @State is a macro in the macOS 27 SDK and its plugin ships only with
// full Xcode, so Command Line Tools installs can't expand it. Views keep their
// tiny bits of local state in this boxed ObservableObject instead. Switch back
// to @State once the project requires a full Xcode toolchain.
final class LocalState<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}

enum Brand {
    static let violet = Color(
        red: 0.57,
        green: 0.40,
        blue: 1.0
    )

    static let lavender = Color(
        red: 0.78,
        green: 0.70,
        blue: 1
    )

    static let mint = Color(
        red: 0.31,
        green: 0.85,
        blue: 0.67
    )

    static let amber = Color(
        red: 1,
        green: 0.76,
        blue: 0.39
    )

    static let background = Color(
        red: 0.065,
        green: 0.065,
        blue: 0.087
    )

    static let gradient = LinearGradient(
        colors: [
            Color(red: 0.50, green: 0.30, blue: 0.98),
            Color(red: 0.65, green: 0.47, blue: 1.00)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct BanishMark: View {
    var size: CGFloat = 42

    var body: some View {
        ZStack {
            RoundedRectangle(
                cornerRadius: size * 0.27,
                style: .continuous
            )
            .fill(Brand.gradient)
            .overlay(
                RoundedRectangle(
                    cornerRadius: size * 0.27,
                    style: .continuous
                )
                .stroke(.white.opacity(0.25), lineWidth: 1)
            )
            .shadow(
                color: Brand.violet.opacity(0.26),
                radius: size * 0.24,
                y: size * 0.08
            )

            Image(systemName: "sparkles")
                .font(.system(
                    size: size * 0.54,
                    weight: .semibold
                ))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct Surface: ViewModifier {
    var radius: CGFloat = 17

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(
                    cornerRadius: radius,
                    style: .continuous
                )
                .fill(.white.opacity(0.046))
            )
            .overlay(
                RoundedRectangle(
                    cornerRadius: radius,
                    style: .continuous
                )
                .strokeBorder(
                    .white.opacity(0.085),
                    lineWidth: 1
                )
            )
    }
}

extension View {
    func surface(_ radius: CGFloat = 17) -> some View {
        modifier(Surface(radius: radius))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 19)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(
                    cornerRadius: 11,
                    style: .continuous
                )
                .fill(Brand.gradient)
            )
            .shadow(
                color: Brand.violet.opacity(enabled ? 0.22 : 0),
                radius: 10,
                y: 4
            )
            .opacity(
                enabled ? (configuration.isPressed ? 0.75 : 1) : 0.40
            )
    }
}

struct Tag: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9, weight: .semibold))
            }

            Text(text)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(color.opacity(0.13))
        )
    }
}

struct ApplicationIcon: View {
    let app: InstalledApp
    var size: CGFloat = 44

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(
            forFile: app.url.path
        ))
        .resizable()
        .interpolation(.high)
        .scaledToFit()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 34

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct Notice: View {
    let title: String
    let message: String
    var symbol = "info.circle.fill"
    var color = Brand.lavender

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .font(.system(size: 16))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))

                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 13)
                .fill(color.opacity(0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13)
                .stroke(color.opacity(0.16), lineWidth: 1)
        )
    }
}

struct PageHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(
                    size: 29,
                    weight: .bold,
                    design: .rounded
                ))

            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
    }
}

struct LoadingState: View {
    let title: String
    let subtitle: String
    var cancel: (() -> Void)? = nil

    @StateObject private var turning = LocalState(false)

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(
                        Brand.violet.opacity(0.12),
                        lineWidth: 6
                    )

                Circle()
                    .trim(from: 0, to: 0.72)
                    .stroke(
                        AngularGradient(
                            colors: [
                                Brand.violet.opacity(0.08),
                                Brand.lavender,
                                Brand.violet
                            ],
                            center: .center
                        ),
                        style: StrokeStyle(
                            lineWidth: 6,
                            lineCap: .round
                        )
                    )
                    .rotationEffect(
                        .degrees(turning.value ? 360 : 0)
                    )
                    .animation(
                        reduceMotion
                            ? nil
                            : .linear(duration: 1.3)
                                .repeatForever(autoreverses: false),
                        value: turning.value
                    )

                BanishMark(size: 49)
            }
            .frame(width: 106, height: 106)
            .padding(.bottom, 9)

            Text(title)
                .font(.system(
                    size: 22,
                    weight: .semibold,
                    design: .rounded
                ))

            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let cancel {
                Button("Cancel", action: cancel)
                    .buttonStyle(.bordered)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            turning.value = true
        }
    }
}

func abbreviated(_ url: URL) -> String {
    (url.path as NSString).abbreviatingWithTildeInPath
}
