import SwiftUI
import WAuthCore

struct TrashScreen: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: UUID?
    @State private var deleting: UUID?

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Trash")
            if model.trash.isEmpty {
                Hero(icon: .trash, color: WD.text2, title: "Trash is empty",
                     message: "Deleted codes wait here for 30 days, in case you need one back.")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    ListGroup {
                        ForEach(model.trash) { entry in
                            Button { chosen = entry.id } label: { row(entry) }.buttonStyle(.plain)
                        }
                    }
                    Footnote(text: "Codes here can't be used to sign in. Each one is deleted for good after 30 days.")
                }
            }
        }
        .bottomSheet(item: $chosen) { id in
            if let entry = model.trash.first(where: { $0.id == id }) {
                SheetPanel {
                    HStack(spacing: 12) {
                        SiteIcon(entry, size: 40)
                        VStack(alignment: .leading) {
                            Text(verbatim: entry.title).wdFont(17, .semibold)
                            Text("\(days(entry)) days left").wdFont(14).foregroundStyle(WD.textSoft)
                        }
                        Spacer()
                        Button { chosen = nil } label: { WDIcon(.close, 20).navButtonFrame() }
                            .accessibilityLabel("Close")
                    }
                    .padding(.horizontal, 20)
                    ListGroup {
                        Row(icon: .retry, title: "Put back", accessory: nil) {
                            model.putBack(id)
                            chosen = nil
                        }
                        Row(icon: .trash, title: "Delete for good", accessory: nil, destructive: true) {
                            chosen = nil
                            deleting = id
                        }
                    }
                }
            }
        }
        .wdAlert(isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                 WDAlertContent(title: "Delete \(model.trash.first { $0.id == deleting }?.title ?? "") for good?",
                                message: "You can't undo this. If 2FA is still on for this site, you could be locked out.",
                                confirmTitle: "Delete for good")) {
            if let deleting { model.deleteForGood(deleting) }
        }
    }

    private func days(_ entry: Entry) -> Int { max(1, Merge.daysLeft(trashed: entry.trashed ?? 0)) }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            SiteIcon(entry)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: entry.title).wdFont(17)
                Text("\(entry.subtitle), \(days(entry)) days left").wdFont(13).foregroundStyle(WD.text2)
            }
            Spacer()
            WDIcon(.chevronRight, 16).foregroundStyle(WD.text2)
        }
        .listRow()
    }
}
