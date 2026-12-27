pragma Singleton
import QtQuick
import Quickshell

// Moving between pages of the settings app: a DriftLink asks, the app opens the page; `find` opens
// it at the row or card the words name.
Singleton {
    signal pageRequested(string id)
    signal rowRequested(string id, string words)

    function open(id) {
        pageRequested(id);
    }
    function find(id, words) {
        rowRequested(id, words);
    }
}
