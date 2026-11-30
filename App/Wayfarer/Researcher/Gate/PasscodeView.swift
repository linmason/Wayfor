import SwiftUI

/// The 6-digit researcher passcode: set on first use (entered twice), then asked for each time.
struct PasscodeView: View {
    enum Mode {
        case set
        case verify
    }

    let mode: Mode
    let onFinish: (_ unlocked: Bool) -> Void

    @Environment(AppModel.self) private var model
    @State private var entered = ""
    @State private var firstEntry: String?
    @State private var message: String?
    @State private var shakeOffset: CGFloat = 0

    private var title: String {
        switch mode {
        case .verify: "Enter the researcher passcode"
        case .set: firstEntry == nil ? "Set a 6-digit researcher passcode" : "Enter the same passcode again"
        }
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("passcode.title")
            dots
                .offset(x: shakeOffset)
            Text(message ?? " ")
                .font(.callout)
                .foregroundStyle(.red)
                .accessibilityIdentifier("passcode.message")
            keypad
            Button("Cancel") { onFinish(false) }
                .accessibilityIdentifier("passcode.cancel")
            Spacer()
        }
        .padding()
    }

    private var dots: some View {
        HStack(spacing: 18) {
            ForEach(0..<PasscodeStore.length, id: \.self) { i in
                Circle()
                    .strokeBorder(Color.primary, lineWidth: 1.5)
                    .background(Circle().fill(i < entered.count ? Color.primary : .clear))
                    .frame(width: 16, height: 16)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(entered.count) of \(PasscodeStore.length) digits entered")
    }

    private var keypad: some View {
        let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]]
        return VStack(spacing: 16) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 24) {
                    ForEach(row, id: \.self) { key in
                        keyButton(key)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func keyButton(_ key: String) -> some View {
        switch key {
        case "":
            Color.clear.frame(width: 76, height: 76)
        case "⌫":
            Button {
                if !entered.isEmpty { entered.removeLast() }
            } label: {
                Image(systemName: "delete.left").font(.title2).frame(width: 76, height: 76)
            }
            .accessibilityLabel("Delete")
            .accessibilityIdentifier("passcode.delete")
        default:
            Button {
                press(key)
            } label: {
                Text(key)
                    .font(.title.weight(.medium))
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(Color(.secondarySystemBackground)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(key)
            .accessibilityIdentifier("passcode.key.\(key)")
        }
    }

    private func press(_ digit: String) {
        guard entered.count < PasscodeStore.length else { return }
        entered.append(digit)
        message = nil
        if entered.count == PasscodeStore.length { submit() }
    }

    private func submit() {
        let code = entered
        switch mode {
        case .verify:
            if model.passcodes.verify(code) {
                onFinish(true)
            } else {
                reject("Wrong passcode")
            }
        case .set:
            guard let first = firstEntry else {
                firstEntry = code
                entered = ""
                return
            }
            if first == code {
                do {
                    try model.passcodes.set(code)
                    onFinish(true)
                } catch {
                    firstEntry = nil
                    reject("Could not save the passcode")
                }
            } else {
                firstEntry = nil
                reject("The two passcodes didn't match. Start again.")
            }
        }
    }

    private func reject(_ text: String) {
        message = text
        entered = ""
        Task {
            for x: CGFloat in [12, -10, 8, -6, 0] {
                withAnimation(.linear(duration: 0.05)) { shakeOffset = x }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }
}
