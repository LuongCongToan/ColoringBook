import SwiftUI

@main
struct ColoringBookApp: App {
    init() {
        KidFonts.register()
        // Fredoka navigation titles in deep purple, to match the design.
        let ink = UIColor(Kid.ink)
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.largeTitleTextAttributes = [.font: KidFonts.ui("Fredoka-Bold", 36), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: KidFonts.ui("Fredoka-SemiBold", 19), .foregroundColor: ink]
        UINavigationBar.appearance().standardAppearance = bar
        UINavigationBar.appearance().scrollEdgeAppearance = bar
        UINavigationBar.appearance().compactAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            root
                // Text without its own font is usually longer copy (lists,
                // sheets, notes): Nunito, the second font.
                .font(Kid.bodyBold(17))
                // No .fontDesign(.rounded) here: it swaps every custom font
                // (Fredoka, Nunito) for SF Rounded.
                .tint(Kid.ink)
                .task {
                    StoreModel.shared.start()
                    #if DEBUG && targetEnvironment(simulator)
                    // `-landscape`: turn the app sideways (the simulators run
                    // without a window to rotate from here).
                    if ProcessInfo.processInfo.arguments.contains("-landscape"),
                       let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                    }
                    // `-renderLaunchCard`: draw the still launch picture.
                    if ProcessInfo.processInfo.arguments.contains("-renderLaunchCard") {
                        print("LAUNCH CARD", LaunchSplash.renderLaunchCard()?.path ?? "failed")
                    }
                    await Showcase.seedIfRequested()
                    await DebugBook.runIfRequested()
                    #endif
                }
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG && targetEnvironment(simulator)
        if DebugBook.wantsReview, let book = DebugBook.reviewBook() {
            PDFPreviewView(book: book)
        } else if let index = Showcase.index(after: "-openPage") {
            // `-openPage N`: My pages' Nth page open for coloring.
            DebugHomeRoot { ShowcasePageRoot(index: index) }
        } else if let index = Showcase.index(after: "-openBook") {
            // `-openBook N`: My books' Nth book in the reader (`-startPage`).
            NavigationStack {
                if BookStore.shared.books.indices.contains(index) {
                    BookReaderView(bookID: BookStore.shared.books[index].id, startPage: DebugBook.startPage)
                }
            }
        } else if ProcessInfo.processInfo.arguments.contains("-paywall") {
            // `-paywall`: the paywall on its own, to check its words.
            PaywallView()
        } else if ProcessInfo.processInfo.arguments.contains("-sketchTest") {
            DebugHomeRoot { CreatePageView() }
        } else if DebugBook.wantsBookList {
            DebugHomeRoot { BookListView() }
                .task {
                    // A shelf with a few books on it.
                    if BookStore.shared.books.count < 3 {
                        for name in ["Mia", "Leo", "Grandma"] { _ = await DebugBook.makeTestLibraryBook(name: name) }
                    }
                }
        } else if DebugBook.wantsReader {
            DebugReaderRoot()
        } else if ProcessInfo.processInfo.arguments.contains("-openBookBuilder") {
            DebugHomeRoot { BookBuilderView() }
        } else {
            AppRoot()
        }
        #else
        AppRoot()
        #endif
    }
}

#if DEBUG && targetEnvironment(simulator)
/// A debug shortcut's screen as the root, with a Home button back to the
/// normal app (as the root it has no Back).
private struct DebugHomeRoot<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var home = false

    var body: some View {
        if home {
            RootTabView()
        } else {
            NavigationStack {
                content()
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            KidCircleButton(symbol: "house.fill", label: "Home") { home = true }
                        }
                        .kidPlainBackground()
                    }
            }
        }
    }
}

/// `-readTestBook`: opens the in-app reader on a freshly made test book,
/// with a Home button back to the normal app (the reader is the root here,
/// so there is no Back).
private struct ShowcasePageRoot: View {
    let index: Int
    @State private var page: (art: LineArt, saved: SavedPage, id: UUID)?

    var body: some View {
        Group {
            if let page {
                ColoringView(art: page.art, pageID: page.id, saved: page.saved)
            } else {
                ProgressView()
            }
        }
        .task {
            let pages = PageStore.shared.pages
            guard pages.indices.contains(index), let (art, saved) = try? await PageStore.shared.load(pages[index].id) else { return }
            page = (art, saved, pages[index].id)
        }
    }
}

private struct DebugReaderRoot: View {
    @State private var bookID: UUID?
    @State private var home = false

    var body: some View {
        if home {
            RootTabView()
        } else {
            NavigationStack {
                if let bookID {
                    BookReaderView(bookID: bookID, startPage: DebugBook.startPage)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                KidCircleButton(symbol: "house.fill", label: "Home") { home = true }
                            }
                            .kidPlainBackground()
                        }
                } else {
                    ProgressView()
                }
            }
            .task { if bookID == nil { bookID = await DebugBook.makeTestLibraryBook() } }
        }
    }
}
#endif
