import SwiftUI

struct PanelView: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("♘").font(.system(size: 24, weight: .medium)).accessibilityHidden(true)
                Text("Автоанализ").font(.system(size: 15, weight: .semibold))
                Spacer()
                Toggle("Автоанализ", isOn: $model.analysisEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(.black)
                    .disabled(!model.canAnalyze && !model.analysisEnabled)
                Button {
                    model.menuOpen.toggle()
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 26)
                        .background(model.menuOpen ? Color.black.opacity(0.08) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Настройки")
            }
            .padding(.horizontal, 15)
            .frame(height: 48)

            Divider()
            resultRow
                .padding(.horizontal, 15)
                .frame(minHeight: 65)

            if model.menuOpen {
                Divider()
                settings.padding(15)
            }
        }
        .frame(width: 350)
        .foregroundStyle(.black)
        .background(.white)
        .environment(\.colorScheme, .light)
    }

    private var resultRow: some View {
        HStack(spacing: 9) {
            if let hint = model.hint {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.statusTitle).font(.caption).foregroundStyle(.secondary)
                    Text(hint.move).font(.system(size: 24, weight: .bold, design: .monospaced))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if model.showEvaluation, let value = hint.evaluation {
                        Text(value).font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 4).strokeBorder(.black))
                    }
                    Text("Stockfish 19").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Image(systemName: model.canAnalyze ? "checkmark.circle" : "viewfinder")
                    .font(.system(size: 22))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.statusTitle).font(.system(size: 14, weight: .semibold))
                    Text(model.statusDetail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if model.permissionNeeded {
                    Button("Разрешить", action: model.requestPermission)
                        .controlSize(.small)
                }
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let hint = model.hint, !hint.continuation.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Продолжение").fontWeight(.semibold)
                    Text(hint.continuation).font(.system(.caption, design: .monospaced))
                        .lineLimit(2)
                }
                Divider()
            }
            Toggle("Показывать оценку", isOn: $model.showEvaluation)
                .toggleStyle(.switch).tint(.black)
            HStack(spacing: 15) {
                Text("Прозрачность панели")
                Slider(value: $model.transparency, in: 0...0.45)
                    .tint(.black).labelsHidden()
                    .accessibilityLabel("Прозрачность панели")
            }
            if model.fenImportAvailable {
                Divider()
                Button(action: model.pastePosition) {
                    Label("Вставить позицию FEN", systemImage: "clipboard")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            if model.manualSelectionAvailable {
                Divider()
                Button(action: model.selectBoard) {
                    Label("Выбрать область вручную", systemImage: "viewfinder")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                if model.usingManualSelection {
                    Button(action: model.resumeAutomaticDetection) {
                        Label("Включить поиск доски", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .font(.system(size: 13))
    }
}
