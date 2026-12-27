import Photos
import SwiftUI

/// Pick another day to look back from.
struct CalendarSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("Day", selection: $date, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal)
                Spacer()
            }
            .navigationTitle("Look back from")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show") {
                        model.show(date: date)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { date = model.date }
    }
}

/// Hide every photo in one of the albums this photo is in.
struct HideAlbumSheet: View {
    let item: MemoryItem
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var albums: [PHAssetCollection] = []

    var body: some View {
        NavigationStack {
            List {
                if albums.isEmpty {
                    Text("This photo isn't in any of your albums.")
                        .foregroundStyle(.secondary)
                } else {
                    Section {
                        ForEach(albums, id: \.localIdentifier) { album in
                            Button {
                                model.hideAlbum(album)
                                dismiss()
                            } label: {
                                Label(album.localizedTitle ?? String(localized: "Untitled album"), systemImage: "rectangle.stack")
                            }
                        }
                    } footer: {
                        Text("Photos in the album you pick won't show up in YearsAgo. You can show them again in Settings.")
                    }
                }
            }
            .navigationTitle("Hide an album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .onAppear { albums = model.library.albums(containing: item.asset) }
    }
}
