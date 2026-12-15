//
//  LogListView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 29/5/25.
//

import SwiftUI
import Shared
import SnifLeafDomain

/// Which part of Live Logs has keyboard focus.
enum LogListFocus: Hashable {
    case search
    case table
}

struct LogListView: View {
    @EnvironmentObject var logListInteractor: LogListInteractor

    @FocusState private var focus: LogListFocus?
    @State private var selectedLog: SnifLeafDomain.LogEntry?
    @State private var showingDetailSheet: Bool = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
           VStack(spacing: 0) {
               // The toolbar actions are not implemented yet, so keep them hidden.
               // CustomToolbarView stays in the project so each action can be added later.

               LogListHeaderView(
                   logListInteractor: logListInteractor,
                   focus: $focus,
                   onMoveToTable: moveFocusToTable
               )
               .frame(maxWidth: .infinity)

               Divider()

               HSplitView {
                   LogListBodyView(
                       logListInteractor: logListInteractor,
                       selectedLog: $selectedLog,
                       focus: $focus
                   )
                   .frame(minWidth: 450)
                   .layoutPriority(1)

  
                   Group {
                       if let log = selectedLog {
                           LogDetailView(log: log)
                               .frame(minWidth: 300)
                       } else {
                           EmptyDetailView()
                               .frame(maxWidth: 300, maxHeight: .infinity)
                               .foregroundColor(.secondary)
                               .padding()
                               .multilineTextAlignment(.center)
                               .overlay(
                                   Text("Select a log to view details")
                                       .font(.headline)
                                       .foregroundColor(.gray)
                               )
                           
                       }
                   }
               }
               .frame(maxWidth: .infinity, maxHeight: .infinity)
           }

           .frame(maxWidth: .infinity, maxHeight: .infinity)
           
           .ignoresSafeArea(.container, edges: [])
           .navigationTitle("Live Network Logs")
           // Escape clears the search first, then the filters. Open dialogs and menus
           // handle Escape themselves before it gets here.
           .onExitCommand {
               logListInteractor.handleEscape()
           }
           // Lets the Command-F and Command-K menu items reach this screen.
           .focusedSceneValue(\.logListCommands, LogListCommandActions(
               focusSearch: { focus = .search },
               clearAllLogs: { logListInteractor.requestClearAll() }
           ))
           .sheet(isPresented: $showingDetailSheet) {
               if let log = selectedLog {
                   LogDetailView(log: log)
                       .frame(minWidth: 600, minHeight: 700)
               }
           }
       }
}

extension LogListView {
    // Down arrow in the search field: go to the table, and pick the first row if none is picked.
    private func moveFocusToTable() {
        if selectedLog == nil {
            selectedLog = logListInteractor.logs.first
        }
        focus = .table
    }
}

// MARK: - Preview (requires full composition root in production)
#if DEBUG
struct LogListView_Previews: PreviewProvider {
    static var previews: some View {
        LogListView()
            .environmentObject(PreviewHelpers.makeLogListInteractor())
            .previewDisplayName("Log List View")
    }
}
#endif
