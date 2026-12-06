// SPDX-License-Identifier: GPL-2.0-or-later
#include "QuickNoteService.h"

#include "Board.h"
#include "Capture.h"
#include "NoteStore.h"
#include "ReminderWords.h"
#include "Shell.h"

#include <KLocalizedString>

#include <QDBusConnection>
#include <QDBusError>

namespace Gooseberry {

namespace {

const QStringList Kinds = {QStringLiteral("window"), QStringLiteral("project"), QStringLiteral("workspace"),
                           QStringLiteral("loose")};


// The line of the note where the words are, when it is not the first: what a
// search shows under the title so the match can be seen. Long lines are cut
// around the words.
QString excerpt(const Note &note, const QString &words)
{
    const QString needle = words.simplified();
    const QString title = note.title();
    if (needle.isEmpty() || title.contains(needle, Qt::CaseInsensitive)) {
        return {};
    }
    const QStringList lines = note.text.split(QLatin1Char('\n'));
    for (const QString &line : lines) {
        const QString plain = line.simplified();
        const qsizetype at = plain.indexOf(needle, 0, Qt::CaseInsensitive);
        if (at < 0) {
            continue;
        }
        constexpr qsizetype Room = 80;
        if (plain.size() <= Room) {
            return plain;
        }
        const qsizetype start = qBound(qsizetype(0), at - (Room - needle.size()) / 2, plain.size() - Room);
        QString cut = plain.mid(start, Room).trimmed();
        if (start > 0) {
            cut.prepend(QStringLiteral("…"));
        }
        if (start + Room < plain.size()) {
            cut.append(QStringLiteral("…"));
        }
        return cut;
    }
    return {};
}

// A time as ISO 8601 with its offset, as every time on the bus is given.
QString isoTime(const QDateTime &time)
{
    return time.toOffsetFromUtc(time.offsetFromUtc()).toString(Qt::ISODate);
}

// Marks a call from the bus, so the changes it makes are not told back as
// changes from elsewhere.
struct Calling {
    explicit Calling(int &depth)
        : m_depth(depth)
    {
        ++m_depth;
    }
    ~Calling() { --m_depth; }
    int &m_depth;
};

} // namespace

QuickNoteService::QuickNoteService(Shell *shell, NoteStore *store, QObject *parent)
    : QObject(parent)
    , m_shell(shell)
    , m_store(store)
    , m_capture(new Capture(store, this))
{
    m_changed.setSingleShot(true);
    m_changed.setInterval(0);
    connect(&m_changed, &QTimer::timeout, this, [this] {
        if (m_open) {
            Q_EMIT Changed(state(m_open));
        }
    });
    for (auto signal : {&Capture::textChanged, &Capture::colourChanged, &Capture::belongingChanged,
                        &Capture::foldersChanged, &Capture::noteChanged, &Capture::reminderChanged,
                        &Capture::pinnedChanged}) {
        connect(m_capture, signal, this, &QuickNoteService::changedElsewhere);
    }
    m_pinned = Pinned();
    m_pinnedCheck.setSingleShot(true);
    m_pinnedCheck.setInterval(0);
    connect(&m_pinnedCheck, &QTimer::timeout, this, &QuickNoteService::checkPinned);
    for (auto signal : {&NoteStore::noteAdded, &NoteStore::noteChanged, &NoteStore::noteRemoved}) {
        connect(m_store, signal, &m_pinnedCheck, qOverload<>(&QTimer::start));
    }
    connect(m_shell, &Shell::backRequested, this, &QuickNoteService::Back);
    connect(m_shell, &Shell::boardShown, this, [this] {
        for (const QString &token : std::as_const(m_boardTokens)) {
            Q_EMIT BoardShown(token);
        }
        m_boardTokens.clear();
    });
}

bool QuickNoteService::publish()
{
    return QDBusConnection::sessionBus().registerObject(QString::fromLatin1(Path), this,
                                                        QDBusConnection::ExportScriptableContents);
}

uint QuickNoteService::ProtocolVersion() const
{
    return Version;
}

QVariantMap QuickNoteService::Start()
{
    Calling calling(m_calling);
    if (!m_open) {
        m_capture->startNew(m_shell->currentContext());
        m_open = true;
    }
    return state(m_open);
}

QVariantMap QuickNoteService::State() const
{
    return state(m_open);
}

QVariantMap QuickNoteService::SetText(const QString &text)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    m_capture->setText(text);
    // The search sends its text at each pause, so it is written at once.
    m_capture->flush();
    return state(m_open);
}

QVariantMap QuickNoteService::SetColour(const QString &colour)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (!isColour(colour)) {
        sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("Unknown colour: %1").arg(colour));
        return {};
    }
    m_capture->setColour(colour);
    return state(m_open);
}

QVariantMap QuickNoteService::SetBelongs(const QString &kind, const QString &project)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (!Kinds.contains(kind)) {
        sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("Unknown place: %1").arg(kind));
        return {};
    }
    // The first Belongs to, read as the two answers: a window sticks the
    // note to it; a project, the workspace and Loose each keep it in a folder
    // and unstick it.
    if (kind == QLatin1String("window")) {
        if (!m_capture->window().isEmpty()) {
            m_capture->setStuck(m_capture->window(), m_capture->app());
        }
        return state(m_open);
    }
    if (kind == QLatin1String("project")) {
        const QString problem = m_capture->makeFolder(project);
        if (!problem.isEmpty()) {
            sendErrorReply(QDBusError::InvalidArgs, problem);
            return {};
        }
    } else if (kind == QLatin1String("workspace")) {
        m_capture->setFolder(m_store->workspaceFolder(m_capture->workspace()));
    } else {
        m_capture->setFolder({});
    }
    m_capture->setStuck({});
    return state(m_open);
}

QVariantMap QuickNoteService::SetFolder(const QString &name)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (name.isEmpty()) {
        m_capture->setFolder({});
    } else {
        const QString problem = m_capture->makeFolder(name);
        if (!problem.isEmpty()) {
            sendErrorReply(QDBusError::InvalidArgs, problem);
            return {};
        }
    }
    return state(m_open);
}

QVariantMap QuickNoteService::SetStuck(const QString &window, const QString &app)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    m_capture->setStuck(window.simplified(), app);
    return state(m_open);
}

QVariantMap QuickNoteService::SetReminder(const QString &when)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (when.isEmpty()) {
        m_capture->clearReminder();
    } else if (when == QLatin1String("opens")) {
        if (m_capture->window().isEmpty()) {
            sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("This note was not written on a window."));
            return {};
        }
        m_capture->setRemindOnOpen();
    } else {
        const QDateTime time = QDateTime::fromString(when, Qt::ISODate);
        if (!time.isValid()) {
            sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("Not a time: %1").arg(when));
            return {};
        }
        m_capture->setRemindAt(time);
    }
    return state(m_open);
}

QVariantMap QuickNoteService::SetChecklist(bool on)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (on != m_capture->checklist()) {
        on ? m_capture->makeChecklist() : m_capture->makePlain();
    }
    return state(m_open);
}

QVariantMap QuickNoteService::SetLineChecked(uint line, bool checked)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    const QVariantList lines = m_capture->lines();
    if (line >= uint(lines.size()) || !lines.at(int(line)).toMap().value(QStringLiteral("item")).toBool()) {
        sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("Line %1 is not an item of the list.").arg(line));
        return {};
    }
    m_capture->setLineChecked(int(line), checked);
    return state(m_open);
}

QVariantMap QuickNoteService::Done()
{
    Calling calling(m_calling);
    if (m_open) {
        m_capture->finish();
        m_open = false;
    }
    return state(m_open);
}

QVariantMap QuickNoteService::TuckAway()
{
    Calling calling(m_calling);
    if (m_open && m_capture->kept()) {
        m_capture->tuckAway();
        m_open = false;
    }
    return state(m_open);
}

QVariantMap QuickNoteService::Remove()
{
    Calling calling(m_calling);
    if (m_open) {
        // To the desktop's trash, never deleted.
        m_capture->remove();
        m_open = false;
    }
    return state(m_open);
}

QVariantMap QuickNoteService::UndoRemove()
{
    Calling calling(m_calling);
    QVariantMap result = state(m_open);
    result.insert(QStringLiteral("restored"), m_capture->undoRemove());
    return result;
}

bool QuickNoteService::OpenBoard(const QString &noteId, const QString &requestToken)
{
    if (!requestToken.isEmpty()) {
        m_boardTokens.append(requestToken);
    }
    m_shell->showBoardOn(noteId);
    return true;
}

QVariantList QuickNoteService::Find(const QString &words, uint limit)
{
    QList<Note> found;
    // No words is every note, for a search's list before anything is typed.
    const bool every = words.simplified().isEmpty();
    for (const Note &note : m_store->notes()) {
        if (every || PlaceNotes::matches(note, words)) {
            found.append(note);
        }
    }
    std::sort(found.begin(), found.end(), [](const Note &a, const Note &b) {
        return a.changed != b.changed ? a.changed > b.changed : a.id > b.id;
    });
    if (limit > 0 && found.size() > qsizetype(limit)) {
        found.resize(limit);
    }
    QVariantList results;
    results.reserve(found.size());
    for (const Note &note : std::as_const(found)) {
        results.append(QVariantMap{
            {QStringLiteral("id"), note.id},
            {QStringLiteral("title"), note.title()},
            {QStringLiteral("excerpt"), excerpt(note, words)},
            {QStringLiteral("colour"), note.colour},
            {QStringLiteral("colourHex"), colourHex(note.colour)},
            {QStringLiteral("folder"), note.folder},
            {QStringLiteral("folderLabel"), note.placeLabel()},
            {QStringLiteral("stuck"), note.isStuck()},
            {QStringLiteral("window"), note.isStuck() ? note.window : QString()},
            {QStringLiteral("app"), note.isStuck() ? note.app : QString()},
            {QStringLiteral("tucked"), note.tucked},
            {QStringLiteral("changed"), note.changed.toOffsetFromUtc(note.changed.offsetFromUtc()).toString(Qt::ISODate)},
            {QStringLiteral("remind"), note.remindOnOpen ? QStringLiteral("opens")
                 : note.remind.isValid() ? note.remind.toOffsetFromUtc(note.remind.offsetFromUtc()).toString(Qt::ISODate)
                                         : QString()},
            {QStringLiteral("done"), note.done.isValid()},
        });
    }
    return results;
}

bool QuickNoteService::OpenNote(const QString &noteId)
{
    if (!m_store->note(noteId)) {
        return false;
    }
    // The card takes the note; what a search had open here is finished.
    if (m_open) {
        m_capture->finish();
        m_open = false;
    }
    m_shell->openNote(noteId);
    return true;
}

bool QuickNoteService::OpenOnCard(const QVariantMap &request)
{
    const QString noteId = request.value(QStringLiteral("id")).toString();
    if (!noteId.isEmpty() && !m_store->note(noteId)) {
        return false;
    }
    // The card takes the note; what a search had open here is finished.
    if (m_open) {
        m_capture->finish();
        m_open = false;
    }
    const QString back = request.value(QStringLiteral("back")).toString().simplified();
    if (noteId.isEmpty()) {
        m_shell->showCaptureWith(request.value(QStringLiteral("text")).toString(), back);
        return true;
    }
    return m_shell->openNoteWith(noteId, back);
}

void QuickNoteService::ToggleCard()
{
    // The card takes over from what a search had open, as OpenOnCard does.
    if (m_open) {
        m_capture->finish();
        m_open = false;
    }
    m_shell->toggleCard();
}

bool QuickNoteService::RemindOnCard(const QVariantMap &request)
{
    const QString text = request.value(QStringLiteral("text")).toString();
    const QDateTime remind = QDateTime::fromString(request.value(QStringLiteral("remind")).toString(), Qt::ISODate);
    if (text.trimmed().isEmpty() || !remind.isValid()) {
        return false;
    }
    // The card takes the note; what a search had open here is finished.
    if (m_open) {
        m_capture->finish();
        m_open = false;
    }
    m_shell->showCaptureWith(text, request.value(QStringLiteral("back")).toString().simplified(), remind);
    return true;
}

QVariantMap QuickNoteService::Edit(const QString &noteId)
{
    Calling calling(m_calling);
    if (!m_store->note(noteId)) {
        sendErrorReply(QDBusError::InvalidArgs, QStringLiteral("There is no note %1.").arg(noteId));
        return {};
    }
    if (m_open && m_capture->noteId() != noteId) {
        m_capture->finish();
        m_open = false;
    }
    if (!m_open) {
        m_open = m_capture->open(noteId);
    }
    return state(m_open);
}

QVariantMap QuickNoteService::SetPinned(bool on)
{
    Calling calling(m_calling);
    if (!m_open) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("No quick note is open; call Start first."));
        return {};
    }
    if (!m_capture->setPinned(on)) {
        sendErrorReply(QDBusError::Failed, m_capture->kept() ? m_capture->problem()
                                                             : QStringLiteral("The note has no words to keep yet."));
        return {};
    }
    return state(m_open);
}

QVariantMap QuickNoteService::Pinned() const
{
    const auto note = m_store->pinnedNote();
    if (!note) {
        return {};
    }
    return {
        {QStringLiteral("id"), note->id},
        {QStringLiteral("title"), note->title()},
        {QStringLiteral("colour"), note->colour},
        {QStringLiteral("colourHex"), colourHex(note->colour)},
    };
}

QVariantMap QuickNoteService::Read(const QString &noteId) const
{
    const auto note = m_store->note(noteId);
    if (!note) {
        return {};
    }
    return {
        {QStringLiteral("id"), note->id},
        {QStringLiteral("title"), note->title()},
        {QStringLiteral("text"), note->text},
        {QStringLiteral("folder"), note->folder},
        {QStringLiteral("folderLabel"), note->placeLabel()},
        {QStringLiteral("changed"), isoTime(note->changed)},
    };
}

QVariantMap QuickNoteService::Create(const QString &text, const QString &folder)
{
    auto problem = [](const QString &words) {
        return QVariantMap{{QStringLiteral("problem"), words}};
    };
    if (text.trimmed().isEmpty()) {
        return problem(i18n("A note needs some words."));
    }
    if (m_store->readOnly()) {
        return problem(i18n("These notes were kept by a newer Gooseberry, so nothing is added to them."));
    }
    // A folder is found by its name as the board shows it, in any case, so
    // "inbox" or "groceries" from the assistant lands where the person
    // expects. Nothing is made: a name that is not a folder is refused.
    const QString wanted = folder.simplified();
    QString found;
    if (!wanted.isEmpty() && wanted.compare(inboxLabel(), Qt::CaseInsensitive) != 0) {
        if (m_store->hasFolder(wanted)) {
            found = wanted;
        } else {
            const QStringList folders = m_store->folders();
            for (const QString &name : folders) {
                if (name.compare(wanted, Qt::CaseInsensitive) == 0) {
                    found = name;
                    break;
                }
            }
        }
        if (found.isEmpty()) {
            return problem(i18n("There is no folder called %1.", wanted));
        }
    }
    // A note of its own, never the one open in this session or on the card:
    // in its folder, stuck to nothing.
    Note note;
    note.text = text;
    note.folder = found;
    const QString id = m_store->create(note);
    if (id.isEmpty()) {
        return problem(m_store->lastError());
    }
    return {
        {QStringLiteral("id"), id},
        {QStringLiteral("title"), m_store->note(id)->title()},
    };
}

void QuickNoteService::checkPinned()
{
    const QVariantMap pinned = Pinned();
    if (pinned != m_pinned) {
        m_pinned = pinned;
        Q_EMIT PinnedChanged(pinned);
    }
}

QVariantMap QuickNoteService::state(bool open) const
{
    const QString remind = m_capture->remindOnOpen() ? QStringLiteral("opens")
        : m_capture->remindAt().isValid() ? m_capture->remindAt().toOffsetFromUtc(m_capture->remindAt().offsetFromUtc()).toString(Qt::ISODate)
                                          : QString();
    // The same choices, in the same order, as Remind on Gooseberry's card,
    // with each time as ISO 8601 for SetReminder.
    QVariantList remindChoices;
    const QVariantList offered = ReminderWords::choices(!m_capture->window().isEmpty());
    for (const QVariant &choice : offered) {
        QVariantMap map = choice.toMap();
        const QDateTime time = map.value(QStringLiteral("time")).toDateTime();
        map.insert(QStringLiteral("time"), time.isValid() ? time.toOffsetFromUtc(time.offsetFromUtc()).toString(Qt::ISODate) : QString());
        remindChoices.append(map);
    }
    // Belongs to, as callers of Milestone 1 read it.
    const QString belongs = m_capture->stuck() ? QStringLiteral("window")
        : m_capture->folder().isEmpty()        ? QStringLiteral("loose")
                                               : QStringLiteral("project");
    QStringList hexes;
    const QStringList names = colourNames();
    for (const QString &name : names) {
        hexes.append(colourHex(name));
    }
    return {
        {QStringLiteral("open"), open},
        {QStringLiteral("id"), m_capture->noteId()},
        {QStringLiteral("kept"), m_capture->kept()},
        {QStringLiteral("pinned"), m_capture->pinned()},
        {QStringLiteral("text"), m_capture->text()},
        {QStringLiteral("colour"), m_capture->colour()},
        {QStringLiteral("colours"), names},
        {QStringLiteral("colourHexes"), hexes},
        {QStringLiteral("belongs"), belongs},
        {QStringLiteral("project"), m_capture->folder()},
        {QStringLiteral("folder"), m_capture->folder()},
        {QStringLiteral("folderLabel"), m_capture->folderLabel()},
        {QStringLiteral("folders"), m_capture->folderChoices()},
        {QStringLiteral("stuck"), m_capture->stuck()},
        {QStringLiteral("windows"), windowChoices()},
        {QStringLiteral("window"), m_capture->window()},
        {QStringLiteral("app"), m_capture->app()},
        {QStringLiteral("workspace"), m_capture->workspace()},
        {QStringLiteral("choices"), choices()},
        {QStringLiteral("readOnly"), m_capture->readOnly()},
        {QStringLiteral("problem"), m_capture->problem()},
        {QStringLiteral("remind"), remind},
        {QStringLiteral("remindLabel"), ReminderWords::label(m_capture->remindAt(), m_capture->remindOnOpen())},
        {QStringLiteral("remindChoices"), remindChoices},
        {QStringLiteral("checklist"), m_capture->checklist()},
        {QStringLiteral("lines"), m_capture->lines()},
    };
}

QVariantList QuickNoteService::choices() const
{
    // Belongs to, for callers of Milestone 1: the window, each folder as a
    // project, and Loose for Inbox. SetBelongs reads them back.
    QVariantList list;
    auto add = [&list](const QString &kind, const QString &label, bool chosen, const QString &project = {}) {
        list.append(QVariantMap{{QStringLiteral("kind"), kind},
                                {QStringLiteral("label"), label},
                                {QStringLiteral("project"), project},
                                {QStringLiteral("chosen"), chosen}});
    };
    const bool stuck = m_capture->stuck();
    if (!m_capture->window().isEmpty()) {
        add(QStringLiteral("window"), i18n("This window · %1", m_capture->window()), stuck);
    }
    const QVariantList folders = m_capture->folderChoices();
    for (const QVariant &choice : folders) {
        const QVariantMap folder = choice.toMap();
        const QString name = folder.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) {
            add(QStringLiteral("loose"), i18n("Inbox"), !stuck && m_capture->folder().isEmpty());
        } else {
            add(QStringLiteral("project"), name, !stuck && folder.value(QStringLiteral("chosen")).toBool(), name);
        }
    }
    return list;
}

QVariantList QuickNoteService::windowChoices() const
{
    // What Stuck to offers, as on the card: the open windows, the one in
    // front first, and the note's own window first of all when it is no
    // longer open. Each a map of window, app, label and chosen.
    QVariantList list;
    const bool stuck = m_capture->stuck();
    auto add = [&list, stuck, this](const QString &window, const QString &app, const QString &appName) {
        const bool chosen = stuck && window == m_capture->window() && app == m_capture->app();
        list.append(QVariantMap{{QStringLiteral("window"), window},
                                {QStringLiteral("app"), app},
                                {QStringLiteral("label"), appName.isEmpty() || appName == window ? window : i18nc("application · document", "%1 · %2", appName, window)},
                                {QStringLiteral("chosen"), chosen}});
    };
    const QVariantList open = m_shell->openWindows();
    bool ownIsOpen = false;
    for (const QVariant &entry : open) {
        const QVariantMap map = entry.toMap();
        ownIsOpen = ownIsOpen
            || (map.value(QStringLiteral("window")).toString() == m_capture->window() && map.value(QStringLiteral("app")).toString() == m_capture->app());
    }
    if (!m_capture->window().isEmpty() && !ownIsOpen) {
        add(m_capture->window(), m_capture->app(), {});
    }
    for (const QVariant &entry : open) {
        const QVariantMap map = entry.toMap();
        add(map.value(QStringLiteral("window")).toString(), map.value(QStringLiteral("app")).toString(),
            map.value(QStringLiteral("appName")).toString());
    }
    return list;
}

void QuickNoteService::changedElsewhere()
{
    if (m_calling > 0 || !m_open) {
        return;
    }
    m_changed.start();
}

} // namespace Gooseberry
