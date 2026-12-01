import AltoolsCore
import SwiftUI

/// A `list` setting: its items in order (drag to reorder, × to remove) above a search box that adds
/// one. Suggestions come from the plugin (`suggest`) or the setting's `options`; with neither, ↩ adds
/// what was typed.
struct PluginListField: View {
  let plugin: PluginHost.Plugin
  let setting: PluginSetting
  @ObservedObject private var host = PluginHost.shared
  @State private var query = ""
  @State private var suggestions: [PluginOutput.Suggestion] = []
  @State private var highlighted = 0
  @State private var searching = false
  @State private var searchTask: Task<Void, Never>?
  @State private var refreshTask: Task<Void, Never>?
  @State private var dropTarget: Int?

  private var items: [String] { PluginSetting.items(host.value(of: setting, for: plugin.id)) }
  private var picksFromSuggestions: Bool { setting.suggest || !setting.options.isEmpty }
  private var typed: String { query.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !items.isEmpty {
        VStack(spacing: 0) {
          ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            if index > 0 { Rectangle().fill(Theme.cardBorder).frame(height: 1) }
            row(item, at: index)
          }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.cardBorder))
      }
      searchField
      if picksFromSuggestions, !typed.isEmpty { suggestionList }
    }
    .task(id: items) { await nameUnlabeledItems() }
  }

  // MARK: Items

  private func row(_ item: String, at index: Int) -> some View {
    let label = host.label(of: item, for: plugin.id)
    return HStack(spacing: 8) {
      Image(systemName: "line.3.horizontal").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint)
      if let symbol = label?.symbol {
        Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 14)
      }
      Text(label?.title ?? item).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
      if let subtitle = label?.subtitle {
        Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(1)
      }
      Spacer(minLength: 8)
      Button { remove(at: index) } label: {
        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20).contentShape(Rectangle())
      }
      .buttonStyle(.plain).foregroundStyle(Theme.dim).help("Remove")
    }
    .padding(.horizontal, 10).frame(height: 32)
    .background(dropTarget == index ? Theme.accent.opacity(0.14) : .clear)
    .contentShape(Rectangle())
    .draggable(item) {
      Text(label?.title ?? item).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 6)
    }
    .dropDestination(for: String.self) { dropped, _ in
      move(dropped.first, to: index)
    } isTargeted: { over in
      if over { dropTarget = index } else if dropTarget == index { dropTarget = nil }
    }
  }

  /// Puts a dragged item at `index`; a string dragged in from elsewhere is refused.
  private func move(_ item: String?, to index: Int) -> Bool {
    var list = items
    guard let item, let from = list.firstIndex(of: item) else { return false }
    list.remove(at: from)
    list.insert(item, at: min(index, list.count))
    save(list)
    return true
  }

  private func remove(at index: Int) {
    var list = items
    guard list.indices.contains(index) else { return }
    list.remove(at: index)
    save(list)
  }

  /// Stores the list and refreshes the plugin a second later, so the notch shows the change before
  /// the next scheduled run.
  private func save(_ list: [String]) {
    host.setValue(PluginSetting.joined(list), of: setting, for: plugin.id)
    refreshTask?.cancel()
    refreshTask = Task {
      try? await Task.sleep(for: .seconds(1))
      if !Task.isCancelled { host.refresh(plugin.id) }
    }
  }

  /// An item with no remembered title (from the default, or typed in before) is named from a search
  /// for the item itself: the suggestion with that value, else the first one.
  private func nameUnlabeledItems() async {
    guard setting.suggest else { return }
    for item in items where host.label(of: item, for: plugin.id) == nil {
      guard !Task.isCancelled, let found = await host.suggestions(plugin.id, for: setting, query: item) else { return }
      if let match = found.first(where: { $0.value == item }) ?? found.first {
        host.remember(PluginOutput.Suggestion(value: item, title: match.title, subtitle: match.subtitle, symbol: match.symbol), for: plugin.id)
      }
    }
  }

  // MARK: Search

  private var searchField: some View {
    HStack(spacing: 7) {
      Image(systemName: picksFromSuggestions ? "magnifyingglass" : "plus")
        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint)
      TextField("", text: $query, prompt: Text(setting.placeholder ?? (picksFromSuggestions ? "Search to add" : "Type and press Return to add"))
        .foregroundStyle(Theme.faint))
        .textFieldStyle(.plain).font(.system(size: 13))
        .onSubmit(addHighlighted)
        .onKeyPress(.downArrow) { step(1) }
        .onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.escape) {
          guard !query.isEmpty else { return .ignored }
          query = ""
          return .handled
        }
      if searching { ProgressView().controlSize(.small) }
    }
    .padding(.horizontal, 12).frame(height: 34)
    .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.cardBorder))
    .onChange(of: query) { search() }
  }

  private var suggestionList: some View {
    VStack(alignment: .leading, spacing: 2) {
      if suggestions.isEmpty {
        Text(searching ? "Searching…" : "Nothing found for “\(typed)”")
          .font(.system(size: 11.5)).foregroundStyle(Theme.faint)
          .padding(.horizontal, 8).frame(height: 28)
      }
      ForEach(Array(suggestions.enumerated()), id: \.offset) { index, suggestion in
        suggestionRow(suggestion, at: index)
      }
    }
    .padding(4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.card, in: RoundedRectangle(cornerRadius: 9))
    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.cardBorder))
  }

  private func suggestionRow(_ suggestion: PluginOutput.Suggestion, at index: Int) -> some View {
    let added = items.contains(suggestion.value)
    return Button { add(suggestion) } label: {
      HStack(spacing: 8) {
        if let symbol = suggestion.symbol {
          Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(Theme.dim).frame(width: 14)
        }
        Text(suggestion.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
        if let subtitle = suggestion.subtitle {
          Text(subtitle).font(.system(size: 11.5)).foregroundStyle(Theme.dim).lineLimit(1)
        }
        Spacer(minLength: 8)
        Image(systemName: added ? "checkmark" : "plus").font(.system(size: 10, weight: .bold))
          .foregroundStyle(added ? Theme.faint : Theme.accent)
      }
      .padding(.horizontal, 8).frame(height: 28)
      .background(index == highlighted && !added ? Theme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain).disabled(added)
    .onHover { if $0 { highlighted = index } }
  }

  private func step(_ delta: Int) -> KeyPress.Result {
    guard !suggestions.isEmpty else { return .ignored }
    highlighted = (highlighted + delta + suggestions.count) % suggestions.count
    return .handled
  }

  /// Options filter at once; the plugin is asked a quarter second after typing stops, and an answer
  /// to text that has since changed is dropped.
  private func search() {
    searchTask?.cancel()
    let text = typed
    guard picksFromSuggestions, !text.isEmpty else {
      suggestions = []
      searching = false
      return
    }
    guard setting.suggest else {
      show(setting.options.filter { $0.localizedCaseInsensitiveContains(text) }.prefix(PluginOutput.maximumSuggestions)
        .map { PluginOutput.Suggestion(value: $0) })
      return
    }
    searching = true
    searchTask = Task {
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      let found = await host.suggestions(plugin.id, for: setting, query: text)
      guard !Task.isCancelled, text == typed else { return }
      show(found ?? [])
      searching = false
    }
  }

  /// ↩ takes the first suggestion that isn't in the list yet.
  private func show(_ found: [PluginOutput.Suggestion]) {
    suggestions = found
    highlighted = found.firstIndex { !items.contains($0.value) } ?? 0
  }

  private func add(_ suggestion: PluginOutput.Suggestion) {
    guard !items.contains(suggestion.value) else { return }
    if setting.suggest { host.remember(suggestion, for: plugin.id) }
    save(items + [suggestion.value])
    query = ""
  }

  private func addHighlighted() {
    if picksFromSuggestions {
      if suggestions.indices.contains(highlighted) { add(suggestions[highlighted]) }
      return
    }
    // Typed text, split like the stored value, so pasting "a, b" adds both.
    var list = items
    for item in PluginSetting.items(query) where !list.contains(item) { list.append(item) }
    guard list != items else { return }
    save(list)
    query = ""
  }
}

#if DEBUG
extension PluginListField {
  /// Debug renders: text already typed and the plugin's answer already in.
  init(plugin: PluginHost.Plugin, setting: PluginSetting, typed: String, suggestions: [PluginOutput.Suggestion]) {
    self.init(plugin: plugin, setting: setting)
    _query = State(initialValue: typed)
    _suggestions = State(initialValue: suggestions)
  }
}
#endif
