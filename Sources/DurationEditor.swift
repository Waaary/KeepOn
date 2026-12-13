import SwiftUI

struct DurationInput {
    var hours: String
    var minutes: String
    var seconds: String

    init(_ total: Int) {
        hours = total >= 3600 ? String(total / 3600) : ""
        minutes = total / 60 % 60 == 0 ? "" : String(total / 60 % 60)
        seconds = total % 60 == 0 ? "" : String(total % 60)
    }

    var total: Int? {
        func value(_ text: String, max: Int) -> Int? {
            if text.isEmpty { return 0 }
            guard text.utf8.count <= 2, text.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = Int(text), number <= max else { return nil }
            return number
        }
        guard let h = value(hours, max: 99), let m = value(minutes, max: 59),
              let s = value(seconds, max: 59) else { return nil }
        return h * 3600 + m * 60 + s
    }
}

struct DurationEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var input: DurationInput
    @FocusState private var focused: Field?
    private enum Field { case hours, minutes, seconds }
    let restarting: Bool
    let blocked: String?
    let onStart: (Int) -> Void

    init(initial: Int, restarting: Bool, blocked: String?, onStart: @escaping (Int) -> Void) {
        _input = State(initialValue: DurationInput(initial))
        self.restarting = restarting
        self.blocked = blocked
        self.onStart = onStart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("自定义时间").font(.headline)
            HStack(spacing: 10) {
                field("时", $input.hours, .hours)
                field("分", $input.minutes, .minutes)
                field("秒", $input.seconds, .seconds)
            }
            if let blocked {
                Text(blocked).font(.callout).foregroundStyle(.secondary)
            } else if input.total == nil {
                Text("小时范围为 0–99，分钟和秒为 0–59。")
                    .font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(restarting ? "重新计时" : "开始保活") {
                    guard let total = input.total, total > 0, blocked == nil else { return }
                    dismiss()
                    onStart(total)
                }
                .keyboardShortcut(.defaultAction)
                .disabled((input.total ?? 0) == 0 || blocked != nil)
            }
        }
        .padding(16).frame(width: 300)
        .onAppear { focused = .hours }
    }

    private func field(_ label: String, _ text: Binding<String>, _ field: Field) -> some View {
        HStack(spacing: 4) {
            TextField(label, text: text, prompt: Text("00"))
                .textFieldStyle(.roundedBorder).multilineTextAlignment(.center)
                .font(.title3.monospacedDigit()).focused($focused, equals: field)
                .accessibilityLabel(label)
            Text(label).foregroundStyle(.secondary).fixedSize()
        }
    }
}
