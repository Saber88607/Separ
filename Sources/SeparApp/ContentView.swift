import SeparCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            PowerHeader(model: model)
            if let error = model.error {
                Label(model.language.describe(error), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if model.isEnabled {
                ActiveServer(server: model.selected, language: model.language)
            } else if let form = model.form {
                AddServerForm(model: model, form: form)
            } else {
                ServerList(model: model) { model.form = ServerForm() }
            }
        }
        .padding(20)
        .frame(width: 360)
        .overlay(alignment: .topTrailing) {
            Button { model.language = model.language.other } label: {
                Label(model.language.other.name, systemImage: "globe")
            }
            .buttonStyle(.borderless).controlSize(.small).padding(12)
            .help(model.language("تغییر زبان", "Change language"))
        }
        .environment(\.layoutDirection, model.language.layoutDirection)
        .task { model.measureAll() }
    }
}

private struct PowerHeader: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 12) {
            Button(action: model.toggle) {
                ZStack {
                    Circle().fill(model.isEnabled ? Color.green : Color.secondary.opacity(0.15))
                    if model.isBusy {
                        ProgressView().controlSize(.regular)
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(model.isEnabled ? Color.white : Color.primary.opacity(0.7))
                    }
                }
                .frame(width: 92, height: 92)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(model.isBusy)
            .help(model.isEnabled ? model.language("غیرفعال کردن", "Turn off") : model.language("فعال کردن", "Turn on"))
            .accessibilityLabel(model.isEnabled ? model.language("غیرفعال کردن DNS", "Turn off custom DNS") : model.language("فعال کردن DNS", "Turn on custom DNS"))

            VStack(spacing: 3) {
                Text(title).font(.title3.bold())
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    private var title: String {
        if model.isBusy { return model.language("کمی صبر کنید…", "One moment…") }
        return model.isEnabled ? model.language("فعال", "On") : model.language("غیرفعال", "Off")
    }

    private var detail: String {
        model.isEnabled
            ? model.language("با خروج از برنامه، DNS قبلی سیستم برمی‌گردد.", "Quitting Separ restores your previous DNS.")
            : model.language("برای فعال کردن، دکمهٔ بالا را بزنید.", "Press the button above to turn it on.")
    }
}

private struct KindBadge: View {
    let kind: String
    let language: Language

    var body: some View {
        Text(verbatim: kind).font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(kind == "IP" ? Color.secondary : Color.accentColor)
            .background((kind == "IP" ? Color.secondary : Color.accentColor).opacity(0.14), in: Capsule())
            .help(kind == "IP" ? language("بدون رمزنگاری", "Not encrypted") : language("رمزنگاری‌شده", "Encrypted"))
    }
}

private struct ActiveServer: View {
    let server: Server
    let language: Language

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(server.name).font(.headline)
                Spacer()
                KindBadge(kind: server.kind, language: language)
            }
            ForEach(server.addresses, id: \.self) { address in
                Text(verbatim: address).font(.body.monospaced()).textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ServerList: View {
    @ObservedObject var model: AppModel
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.language("سرورها", "Servers")).font(.headline)
                Spacer()
                Button(model.language("سنجش سرعت", "Test Speed"), action: model.measureAll)
                    .buttonStyle(.link).disabled(model.isMeasuring || model.isBusy)
            }
            if model.servers.count > 6 {
                ScrollView { rows }.frame(height: 312)
            } else {
                rows
            }
            Button(action: onAdd) {
                Label(model.language("افزودن سرور", "Add Server"), systemImage: "plus").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(model.isBusy)
        }
    }

    private var rows: some View {
        VStack(spacing: 4) {
            ForEach(model.servers) { ServerRow(model: model, server: $0) }
        }
    }
}

private struct ServerRow: View {
    @ObservedObject var model: AppModel
    let server: Server

    private var isSelected: Bool { model.selectedID == server.id }

    var body: some View {
        HStack(spacing: 8) {
            Button { model.select(server) } label: {
                HStack(spacing: 10) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(server.name).lineLimit(1)
                            KindBadge(kind: server.kind, language: model.language)
                        }
                        Text(verbatim: server.addresses[0])
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    speed
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if model.isCustom(server) {
                Button { model.remove(server) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help(model.language("حذف سرور", "Delete server"))
                    .accessibilityLabel(model.language("حذف \(server.name)", "Delete \(server.name)"))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .disabled(model.isBusy)
    }

    @ViewBuilder private var speed: some View {
        switch model.latency[server.id] {
        case .measuring: ProgressView().controlSize(.small)
        case .milliseconds(let ms):
            Text(verbatim: "\(ms) ms").font(.callout.monospacedDigit())
                .foregroundStyle(ms < 150 ? Color.green : Color.orange)
                .environment(\.layoutDirection, .leftToRight)
        case .noAnswer: Text(model.language("بی‌پاسخ", "No answer")).font(.callout).foregroundStyle(.red)
        case nil: EmptyView()
        }
    }
}

struct AddServerForm: View {
    @ObservedObject var model: AppModel
    @ObservedObject var form: ServerForm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.language("سرور جدید", "New Server")).font(.headline)
            field(model.language("نام (اختیاری)", "Name (optional)"), text: $form.name, error: nil, isAddress: false)
            VStack(alignment: .leading, spacing: 6) {
                field(model.language("آدرس", "Address"), text: $form.primary, error: form.primaryError.map(describe))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "IP    1.1.1.1")
                    Text(verbatim: "DoH   https://dns.example/dns-query")
                    Text(verbatim: "DoT   tls://dns.example")
                }
                .font(.caption.monospaced()).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.layoutDirection, .leftToRight)
            }
            field(model.language("آدرس دوم (اختیاری)", "Second address (optional)"), text: $form.secondary, error: form.secondaryError.map(describe))
            HStack {
                Button { if let addresses = form.validate() { model.add(name: form.name, addresses: addresses); model.form = nil } } label: { Text(model.language("ذخیره", "Save")).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                Button { model.form = nil } label: { Text(model.language("انصراف", "Cancel")).frame(maxWidth: .infinity) }
                    .keyboardShortcut(.cancelAction)
            }
            .controlSize(.large)
        }
    }

    private func describe(_ problem: ServerForm.Problem) -> String {
        switch problem {
        case .invalid: return model.language("این آدرس درست نیست. به شکل یکی از نمونه‌ها واردش کنید.", "This address isn't valid. Use one of the formats shown.")
        case .mixed: return model.language("هر دو آدرس باید IP باشند، یا هر دو DoH یا DoT.", "Both addresses must be IPs, or both must be DoH or DoT.")
        }
    }

    private func field(_ title: String, text: Binding<String>, error: String?, isAddress: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout)
            TextField(title, text: text, prompt: Text(verbatim: ""))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(isAddress ? .body.monospaced() : .body)
                .multilineTextAlignment(isAddress || model.language == .en ? .leading : .trailing)
                .environment(\.layoutDirection, .leftToRight)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.red, lineWidth: error == nil ? 0 : 1.5))
            if let error {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
