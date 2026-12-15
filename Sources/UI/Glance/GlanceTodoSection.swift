import SwiftUI

struct GlanceTodoSection: View {
    let todos: [V1GlanceTodoDTO]
    let sources: [String: V1GlanceSourcePreviewDTO]
    let updatingTodoId: String?
    @Binding var showClosed: Bool
    let onPatchTodo: (V1GlanceTodoDTO, GlanceTodoStatus, Bool) -> Void
    let onOpenMessageId: (String) -> Void

    private var openTodos: [V1GlanceTodoDTO] {
        todos.filter { $0.status == .open }
    }

    private var closedTodos: [V1GlanceTodoDTO] {
        todos.filter { $0.status != .open }
    }

    private var viewingClosed: Bool {
        showClosed && !closedTodos.isEmpty
    }

    private var visibleTodos: [V1GlanceTodoDTO] {
        viewingClosed ? closedTodos : openTodos
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerRow

            if visibleTodos.isEmpty {
                Text(viewingClosed ? "暂无记录" : "暂无待办")
                    .font(.system(size: 13))
                    .foregroundStyle(MailTheme.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                    .background(
                        MailTheme.subtleSurface,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                    )
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(visibleTodos) { todo in
                        todoRow(todo)
                    }
                }
            }
        }
        .mailCard(padding: 14)
        .id(GlanceSectionAnchor.todos)
    }

    private var headerRow: some View {
        HStack(spacing: 7) {
            Image(systemName: "checklist")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(MailTheme.digestPurple)

            Text("待办")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(MailTheme.ink)

            if !openTodos.isEmpty {
                Text("\(openTodos.count)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(MailTheme.digestPurple)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        MailTheme.aiSoftBg,
                        in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous)
                    )
            }

            Spacer()

            if !closedTodos.isEmpty {
                Button(viewingClosed ? "返回待办" : "已处理 \(closedTodos.count)") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showClosed = !viewingClosed
                    }
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(MailTheme.accent)
                .buttonStyle(.plain)
            }
        }
    }

    private func todoRow(_ todo: V1GlanceTodoDTO) -> some View {
        let isOpen = todo.status == .open
        let isDone = todo.status == .done
        let isBusy = updatingTodoId == todo.id
        let resolvedSources = resolvedSources(for: todo)
        let singleSource = resolvedSources.count == 1 ? resolvedSources.first : nil
        let fallbackMessageId = resolvedSources.isEmpty ? todo.sourceMessageIds.first : nil
        let hasMetaRow = todo.priority == .high
            || !(todo.dueAt?.isEmpty ?? true)
            || todo.status == .dismissed
            || singleSource != nil
            || fallbackMessageId != nil

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    onPatchTodo(todo, isDone ? .open : .done, false)
                } label: {
                    Image(systemName: isDone ? "checkmark.square.fill" : "square")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(isDone ? MailTheme.accent : MailTheme.tertiaryInk)
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)
                .disabled(isBusy)
                .accessibilityLabel(isDone ? "重新打开待办" : "完成待办")

                VStack(alignment: .leading, spacing: 3) {
                    Text(todo.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isOpen ? MailTheme.ink : MailTheme.secondaryInk)
                        .strikethrough(!isOpen)
                        .fixedSize(horizontal: false, vertical: true)

                    if !todo.detail.isEmpty {
                        Text(todo.detail)
                            .font(.system(size: 12.5))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 4)

                if isBusy {
                    ProgressView()
                        .controlSize(.small)
                } else if isOpen {
                    Button {
                        onPatchTodo(todo, .dismissed, false)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MailTheme.tertiaryInk)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("忽略")
                } else {
                    Button {
                        onPatchTodo(todo, .open, false)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MailTheme.secondaryInk)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("恢复")
                }
            }

            if resolvedSources.count > 1 {
                WrapHStackLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(resolvedSources) { src in
                        Button {
                            onOpenMessageId(src.id)
                        } label: {
                            HStack(spacing: 5) {
                                if !src.isRead {
                                    Circle()
                                        .fill(MailTheme.unreadBlue)
                                        .frame(width: 5, height: 5)
                                }
                                Text(src.subject.isEmpty ? "（无主题）" : src.subject)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(MailTheme.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                MailTheme.surface,
                                in: RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: MailTheme.Radius.badge, style: .continuous)
                                    .stroke(MailTheme.divider, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 29)
            }

            if hasMetaRow {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        if todo.priority == .high {
                            metaBadge(text: "紧急", fg: MailTheme.urgentFg, bg: MailTheme.urgentBg)
                        }
                        if let dueAt = todo.dueAt, !dueAt.isEmpty {
                            metaBadge(text: dueAt, fg: MailTheme.digestPurple, bg: MailTheme.aiSoftBg)
                        }
                        if todo.status == .dismissed {
                            metaBadge(text: "已忽略", fg: MailTheme.secondaryInk, bg: MailTheme.surface)
                        }
                    }

                    Spacer(minLength: 4)

                    if let single = singleSource {
                        Button {
                            onOpenMessageId(single.id)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(single.subject.isEmpty ? "原邮件" : single.subject)
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(MailTheme.secondaryInk)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: 190, alignment: .trailing)
                    } else if let fallbackMessageId {
                        Button {
                            onOpenMessageId(fallbackMessageId)
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("原邮件")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(MailTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 29)
            }
        }
        .padding(12)
        .background(
            isOpen ? MailTheme.subtleSurface : MailTheme.subtleSurface.opacity(0.6),
            in: RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: MailTheme.Radius.control, style: .continuous)
                .stroke(MailTheme.divider, lineWidth: 1)
        )
        .opacity(isOpen ? 1 : 0.78)
        .contextMenu {
            if isOpen {
                Button {
                    onPatchTodo(todo, .done, true)
                } label: {
                    Label("完成并标为已读", systemImage: "checkmark.circle.fill")
                }
                Button {
                    onPatchTodo(todo, .done, false)
                } label: {
                    Label("标记完成", systemImage: "checkmark.square")
                }
                Button {
                    onPatchTodo(todo, .dismissed, false)
                } label: {
                    Label("忽略待办", systemImage: "xmark.circle")
                }
            } else {
                Button {
                    onPatchTodo(todo, .open, false)
                } label: {
                    Label("恢复待办", systemImage: "arrow.uturn.backward")
                }
            }
            if let firstId = todo.sourceMessageIds.first {
                Divider()
                Button {
                    onOpenMessageId(firstId)
                } label: {
                    Label("打开关联邮件", systemImage: "envelope")
                }
            }
        }
    }

    private func resolvedSources(for todo: V1GlanceTodoDTO) -> [V1GlanceSourcePreviewDTO] {
        if !todo.sources.isEmpty {
            return todo.sources
        }
        return todo.sourceMessageIds.compactMap { sources[$0] }
    }

    private func metaBadge(text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(bg, in: RoundedRectangle(cornerRadius: MailTheme.Radius.compactBadge, style: .continuous))
    }
}
