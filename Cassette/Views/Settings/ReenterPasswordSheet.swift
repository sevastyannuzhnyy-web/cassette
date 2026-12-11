import SwiftUI

/// Сервер отверг сохранённый пароль: ввод нового прямо здесь. Пока его нет, к серверу ничего не уходит.
struct ReenterPasswordSheet: View {
    @State private var model: ReenterPasswordViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    private let server: ServerSnapshot?

    init(serverService: any ServerServiceProtocol, server: ServerSnapshot?) {
        _model = State(initialValue: ReenterPasswordViewModel(serverService: serverService))
        self.server = server
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(text: $model.password) { Text(verbatim: "Пароль") }
                        .textContentType(.password)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .onChange(of: model.password) { model.passwordEdited() }
                        .disabled(model.phase == .checking)
                } header: {
                    Text(verbatim: intro)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .padding(.bottom, CassetteSpacing.s)
                } footer: {
                    status
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text(verbatim: "Новый пароль"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text(verbatim: "Позже") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.phase == .checking {
                        ProgressView()
                    } else {
                        Button(action: save) { Text(verbatim: "Сохранить") }
                            .disabled(!model.canSave)
                    }
                }
            }
        }
        .onAppear { focused = true }
        .onDisappear { model.retryTask?.cancel() }
    }

    private var intro: String {
        let host = server.flatMap { URL(string: $0.baseURL)?.host } ?? "Сервер"
        let user = server.map { " для «\($0.username)»" } ?? ""
        return "Пароль от сервера сменился, введи новый. \(host) больше не принимает сохранённый пароль\(user); пока нового нет, Moozig к серверу не обращается."
    }

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .editing:
            EmptyView()
        case .checking:
            Text(verbatim: "Проверяю пароль…")
        case .wrongPassword:
            Text(verbatim: "Сервер не принял этот пароль.")
                .foregroundStyle(.red)
        case .locked(let until):
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(1, Int(until.timeIntervalSince(context.date).rounded(.up)))
                Text(verbatim: "Сервер временно закрыл вход после неудачных попыток. Подожди \(seconds) с, попробую сам.")
                    .monospacedDigit()
            }
        case .failed(let message):
            Text(verbatim: message)
                .foregroundStyle(.red)
        }
    }

    private func save() {
        guard model.canSave else { return }
        Task { await model.save() }
    }
}
