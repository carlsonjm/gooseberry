// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <QDBusContext>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

namespace Gooseberry {

class Capture;
class NoteStore;
class Shell;

// The quick note, offered on the session bus to a desktop search that draws
// the note pad in its own window (docs/DESKTOP.md § Tettegouche). The search
// holds no notes: every change it sends is written before the call returns,
// and what it gets back is always the note as Gooseberry keeps it. The
// session is the search's own, apart from the note on Gooseberry's card.
class QuickNoteService : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.carlsonjm.Gooseberry.QuickNote")

public:
    static constexpr uint Version = 1;
    static constexpr const char *Path = "/QuickNote";

    QuickNoteService(Shell *shell, NoteStore *store, QObject *parent = nullptr);

    // Registers the interface on the session bus.
    bool publish();

public Q_SLOTS:
    Q_SCRIPTABLE uint ProtocolVersion() const;
    // Starts a note, or resumes the one the last Start began that has not
    // been finished.
    Q_SCRIPTABLE QVariantMap Start();
    Q_SCRIPTABLE QVariantMap State() const;
    Q_SCRIPTABLE QVariantMap SetText(const QString &text);
    Q_SCRIPTABLE QVariantMap SetColour(const QString &colour);
    // Kept for callers of Milestone 1; SetFolder and SetStuck replace it.
    Q_SCRIPTABLE QVariantMap SetBelongs(const QString &kind, const QString &project);
    // Added in version 1, from Milestone 1; a caller that does not know them
    // ignores them. A reminder: an ISO 8601 time, "opens" for the next time
    // the note's window opens, or empty for none.
    Q_SCRIPTABLE QVariantMap SetReminder(const QString &when);
    Q_SCRIPTABLE QVariantMap SetChecklist(bool on);
    Q_SCRIPTABLE QVariantMap SetLineChecked(uint line, bool checked);
    // Added in version 1, from Milestone 2. The folder, by name, empty for
    // Inbox; a new name makes the folder. The window to stick to, by its
    // document's name and application; an empty window unsticks.
    Q_SCRIPTABLE QVariantMap SetFolder(const QString &name);
    Q_SCRIPTABLE QVariantMap SetStuck(const QString &window, const QString &app);
    Q_SCRIPTABLE QVariantMap Done();
    Q_SCRIPTABLE QVariantMap TuckAway();
    Q_SCRIPTABLE QVariantMap Remove();
    Q_SCRIPTABLE QVariantMap UndoRemove();
    // Opens the board on the note's place, as an ordinary window. BoardShown
    // follows with the same token once the window has drawn its first frame.
    Q_SCRIPTABLE bool OpenBoard(const QString &noteId, const QString &requestToken);
    // Added in version 1, from Milestone 4. The notes with those words, as
    // the board's search finds them, the most recently changed first and no
    // more than limit; 0 is no limit. Each a dictionary, as DESKTOP.md lists.
    Q_SCRIPTABLE QVariantList Find(const QString &words, uint limit);
    // Opens the note on Gooseberry's own card, as a tap on the board does.
    Q_SCRIPTABLE bool OpenNote(const QString &noteId);
    // Added in version 1, from Notes 1.1. Opens Gooseberry's own card on the
    // note "id", or on a new note holding "text" when there is no id. With
    // "back", the card has a bar of those words on top, and taking it sends
    // Back and puts the card away. False when there is no such note.
    Q_SCRIPTABLE bool OpenOnCard(const QVariantMap &request);
    // Added after Notes 1.1, within version 1. What the Capture action does,
    // asked over the bus of a Gooseberry already running, so nothing is
    // launched and the desktop shows no application starting.
    Q_SCRIPTABLE void ToggleCard();
    // Added in version 1, after Notes 1.1. Opens Gooseberry's own card on a
    // new note holding "text" with its reminder set to "remind", an ISO 8601
    // time, and "back" as OpenOnCard takes it. False, and nothing is opened
    // or kept, without words or with anything that is not a time.
    Q_SCRIPTABLE bool RemindOnCard(const QVariantMap &request);
    // Added in version 1, from Notes 1.1. Makes that note the open one, for
    // the search to write on, finishing the one open before.
    Q_SCRIPTABLE QVariantMap Edit(const QString &noteId);
    // Added in version 1, from Notes 1.1. Pins the open note, unpinning any
    // other, or unpins it; and the pinned note, for a panel to keep in sight.
    Q_SCRIPTABLE QVariantMap SetPinned(bool on);
    Q_SCRIPTABLE QVariantMap Pinned() const;
    // Added in version 1, for the assistant's notes tool (DECISIONS.md §
    // Notes are a tool for the assistant). The whole of one note, changing
    // and opening nothing; an empty dictionary for an id that is not there.
    Q_SCRIPTABLE QVariantMap Read(const QString &noteId) const;
    // Keeps a new note with that text in that folder, empty for Inbox, in
    // one call and apart from the note this session has open. A folder that
    // is not there is not made: nothing is kept and "problem" says why.
    Q_SCRIPTABLE QVariantMap Create(const QString &text, const QString &folder);

Q_SIGNALS:
    // The note changed by something other than a call here: the board, the
    // card or another program writing its file.
    Q_SCRIPTABLE void Changed(const QVariantMap &state);
    Q_SCRIPTABLE void BoardShown(const QString &requestToken);
    // The pinned note, or its first words or colour, changed: what Pinned
    // gives.
    Q_SCRIPTABLE void PinnedChanged(const QVariantMap &pinned);
    // Added in version 1, from Notes 1.1. The card's way back, which an
    // OpenOnCard with "back" asked for, was taken.
    Q_SCRIPTABLE void Back();

private:
    QVariantMap state(bool open) const;
    QVariantList choices() const;
    QVariantList windowChoices() const;
    void changedElsewhere();
    void checkPinned();

    Shell *m_shell;
    NoteStore *m_store;
    Capture *m_capture;
    bool m_open = false;
    int m_calling = 0;
    // Tokens of OpenBoard calls waiting for the board's first frame.
    QStringList m_boardTokens;
    // One change from elsewhere can touch text, colour and place at once;
    // it is told once.
    QTimer m_changed;
    // The pinned note as last told, so it is told only when it changes.
    // Pinning one note unpins another in two writes; it is looked at once
    // both are done.
    QVariantMap m_pinned;
    QTimer m_pinnedCheck;
};

} // namespace Gooseberry
