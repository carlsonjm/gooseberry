// SPDX-License-Identifier: GPL-2.0-or-later
// The quick note's session-bus interface, used as a desktop search would use
// it: by a client that is not Gooseberry and loads none of its code. The test
// starts the real Gooseberry on a private bus, in a home of its own, drives the
// quick note through the bus alone, and reads the note files from disk to see
// what was kept.
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QDBusMetaType>
#include <QDBusReply>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

namespace {

const QString Service = QStringLiteral("io.github.carlsonjm.gooseberry");
const QString Path = QStringLiteral("/QuickNote");
const QString Interface = QStringLiteral("io.github.carlsonjm.Gooseberry.QuickNote");

// A note file read as text: its header keys and the text under them.
struct NoteFile {
    QMap<QString, QString> header;
    QString text;
    bool exists = false;
};

NoteFile readNote(const QString &path)
{
    NoteFile note;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return note;
    }
    note.exists = true;
    const QString content = QString::fromUtf8(file.readAll());
    const qsizetype end = content.indexOf(QLatin1String("\n---\n"), 3);
    if (!content.startsWith(QLatin1String("---\n")) || end < 0) {
        note.text = content;
        return note;
    }
    for (const QString &line : content.mid(4, end - 4).split(QLatin1Char('\n'))) {
        const qsizetype colon = line.indexOf(QLatin1Char(':'));
        if (colon > 0) {
            QString value = line.mid(colon + 1).trimmed();
            if (value.startsWith(QLatin1Char('"')) && value.endsWith(QLatin1Char('"'))) {
                value = value.mid(1, value.size() - 2);
            }
            note.header.insert(line.left(colon).trimmed(), value);
        }
    }
    note.text = content.mid(end + 5);
    return note;
}

// A dictionary inside the reply, however the bus delivered it.
QVariantMap asMap(const QVariant &value)
{
    if (value.canConvert<QDBusArgument>()) {
        return qdbus_cast<QVariantMap>(value.value<QDBusArgument>());
    }
    return value.toMap();
}

QVariantList asList(const QVariant &value)
{
    if (value.canConvert<QDBusArgument>()) {
        return qdbus_cast<QVariantList>(value.value<QDBusArgument>());
    }
    return value.toList();
}

} // namespace

class QuickNoteBusTest : public QObject
{
    Q_OBJECT

public:
    explicit QuickNoteBusTest(const QString &home)
        : m_home(home)
    {
    }

private:
    QString m_home;
    QProcess m_gooseberry;
    std::unique_ptr<QDBusInterface> m_note;

    QString folder() const { return m_home + QStringLiteral("/Documents/Gooseberry"); }
    // Where the note is: in the notes folder, which is Inbox, or one of its
    // folders.
    QString pathOf(const QString &id) const
    {
        const QString name = id + QStringLiteral(".md");
        const QDir dir(folder());
        if (dir.exists(name)) {
            return dir.filePath(name);
        }
        for (const QString &sub : dir.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
            if (QFile::exists(dir.filePath(sub + QLatin1Char('/') + name))) {
                return dir.filePath(sub + QLatin1Char('/') + name);
            }
        }
        return dir.filePath(name);
    }

    QVariantMap call(const QString &method, const QVariantList &arguments = {})
    {
        const QDBusMessage reply = m_note->callWithArgumentList(QDBus::Block, method, arguments);
        if (reply.type() != QDBusMessage::ReplyMessage) {
            qWarning().noquote() << method << reply.errorMessage();
            return {};
        }
        return asMap(reply.arguments().value(0));
    }

private Q_SLOTS:
    void initTestCase()
    {
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(QStringLiteral("HOME"), m_home);
        environment.insert(QStringLiteral("XDG_DATA_HOME"), m_home + QStringLiteral("/share"));
        environment.insert(QStringLiteral("XDG_CONFIG_HOME"), m_home + QStringLiteral("/config"));
        environment.insert(QStringLiteral("XDG_CACHE_HOME"), m_home + QStringLiteral("/cache"));
        environment.insert(QStringLiteral("XDG_STATE_HOME"), m_home + QStringLiteral("/state"));
        environment.insert(QStringLiteral("GOOSEBERRY_FOLDER"), folder());
        environment.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("offscreen"));
        environment.insert(QStringLiteral("QT_QUICK_BACKEND"), QStringLiteral("software"));
        environment.remove(QStringLiteral("WAYLAND_DISPLAY"));
        environment.remove(QStringLiteral("DISPLAY"));
        m_gooseberry.setProcessEnvironment(environment);
        m_gooseberry.setProcessChannelMode(QProcess::ForwardedErrorChannel);
        // A folder already in use, as the checks here expect: a brand new
        // one would start with the welcome note.
        QVERIFY(QDir().mkpath(folder()));
        QFile marker(folder() + QStringLiteral("/.gooseberry"));
        QVERIFY(marker.open(QIODevice::WriteOnly | QIODevice::Truncate));
        marker.write("format: 2\n");
        marker.close();
        m_gooseberry.start(QStringLiteral(GOOSEBERRY_BINARY), {QStringLiteral("--background")});
        QVERIFY(m_gooseberry.waitForStarted());
        QTRY_VERIFY_WITH_TIMEOUT(QDBusConnection::sessionBus().interface()->isServiceRegistered(Service), 15000);
        m_note = std::make_unique<QDBusInterface>(Service, Path, Interface);
        QVERIFY2(m_note->isValid(), qPrintable(m_note->lastError().message()));
    }

    void cleanupTestCase()
    {
        m_gooseberry.terminate();
        m_gooseberry.waitForFinished(5000);
    }

    void protocolVersion()
    {
        const QDBusReply<uint> version = m_note->call(QStringLiteral("ProtocolVersion"));
        QVERIFY(version.isValid());
        QCOMPARE(version.value(), 1u);
    }

    // From Milestone 3: which windows have stuck notes. With no desktop to
    // report windows, none is told, and nothing is shown or stuck.
    void stuckNotesWithoutWindows()
    {
        QDBusInterface stuck(Service, QStringLiteral("/StuckNotes"), QStringLiteral("io.github.carlsonjm.Gooseberry.StuckNotes"));
        QVERIFY2(stuck.isValid(), qPrintable(stuck.lastError().message()));
        const QDBusReply<uint> version = stuck.call(QStringLiteral("ProtocolVersion"));
        QVERIFY(version.isValid());
        QCOMPARE(version.value(), 1u);
        const QDBusMessage windows = stuck.call(QStringLiteral("Windows"));
        QCOMPARE(windows.type(), QDBusMessage::ReplyMessage);
        QCOMPARE(windows.signature(), QStringLiteral("av"));
        QVERIFY(asList(windows.arguments().value(0)).isEmpty());
        const QDBusReply<bool> toggled = stuck.call(QStringLiteral("Toggle"), QString(), QStringLiteral("plan.md — Kate"),
                                                    QStringLiteral("org.kde.kate"));
        QVERIFY(toggled.isValid());
        QVERIFY(!toggled.value());
        const QDBusReply<bool> stuckTo = stuck.call(QStringLiteral("StickTo"), QStringLiteral("no-such-note"), QString(),
                                                    QStringLiteral("plan.md — Kate"), QStringLiteral("org.kde.kate"));
        QVERIFY(stuckTo.isValid());
        QVERIFY(!stuckTo.value());
        const QDBusReply<bool> shown = stuck.call(QStringLiteral("Show"), QString(), QStringLiteral("plan.md — Kate"),
                                                  QStringLiteral("org.kde.kate"));
        QVERIFY(shown.isValid());
        QVERIFY(!shown.value());
        const QDBusReply<bool> started = stuck.call(QStringLiteral("NewOn"), QString(), QStringLiteral("plan.md — Kate"),
                                                    QStringLiteral("org.kde.kate"));
        QVERIFY(started.isValid());
        QVERIFY(!started.value());
        for (const bool paused : {true, false}) {
            const QDBusMessage pause = stuck.call(QStringLiteral("Pause"), paused);
            QCOMPARE(pause.type(), QDBusMessage::ReplyMessage);
        }
        const QDBusMessage hidden = stuck.call(QStringLiteral("Hide"));
        QCOMPARE(hidden.type(), QDBusMessage::ReplyMessage);
        // A panel drawing folded notes as its island says so, and stops.
        for (const bool drawn : {true, true, false}) {
            const QDBusMessage held = stuck.call(QStringLiteral("DrawFolded"), drawn);
            QCOMPARE(held.type(), QDBusMessage::ReplyMessage);
        }
    }

    // Start gives an empty note with everything a pad needs to draw it, and
    // nothing is kept until it has text.
    void startOffersAnEmptyNote()
    {
        const QVariantMap state = call(QStringLiteral("Start"));
        QVERIFY(state.value(QStringLiteral("open")).toBool());
        QVERIFY(!state.value(QStringLiteral("kept")).toBool());
        QCOMPARE(state.value(QStringLiteral("text")).toString(), QString());
        QCOMPARE(state.value(QStringLiteral("colour")).toString(), QStringLiteral("butter"));
        QCOMPARE(state.value(QStringLiteral("colours")).toStringList(),
                 (QStringList{QStringLiteral("butter"), QStringLiteral("rhyolite"), QStringLiteral("lake"),
                              QStringLiteral("lichen"), QStringLiteral("stone")}));
        QCOMPARE(state.value(QStringLiteral("colourHexes")).toStringList().value(2), QStringLiteral("#9ED6CB"));
        QCOMPARE(state.value(QStringLiteral("belongs")).toString(), QStringLiteral("loose"));
        QStringList kinds;
        for (const QVariant &choice : asList(state.value(QStringLiteral("choices")))) {
            kinds.append(asMap(choice).value(QStringLiteral("kind")).toString());
        }
        QCOMPARE(kinds, QStringList{QStringLiteral("loose")});
        // From Milestone 2: the folder, Inbox; what Folder offers; not stuck,
        // and no windows open on a bus with no desktop.
        QCOMPARE(state.value(QStringLiteral("folder")).toString(), QString());
        QCOMPARE(state.value(QStringLiteral("folderLabel")).toString(), QStringLiteral("Inbox"));
        const QVariantList folders = asList(state.value(QStringLiteral("folders")));
        QCOMPARE(folders.size(), 1);
        QCOMPARE(asMap(folders.first()).value(QStringLiteral("label")).toString(), QStringLiteral("Inbox"));
        QVERIFY(asMap(folders.first()).value(QStringLiteral("chosen")).toBool());
        QVERIFY(!state.value(QStringLiteral("stuck")).toBool());
        QVERIFY(asList(state.value(QStringLiteral("windows"))).isEmpty());
        QVERIFY(QDir(folder()).entryList({QStringLiteral("*.md")}, QDir::Files).isEmpty());
    }

    // Each change is on disk when its call returns, and Start again resumes
    // the same note.
    void changesAreKeptAsTheyCome()
    {
        QVariantMap state = call(QStringLiteral("SetText"), {QStringLiteral("F")});
        QVERIFY(state.value(QStringLiteral("kept")).toBool());
        const QString id = state.value(QStringLiteral("id")).toString();
        QVERIFY(!id.isEmpty());
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("F"));

        call(QStringLiteral("SetText"), {QStringLiteral("Flick threshold")});
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("Flick threshold"));

        state = call(QStringLiteral("SetColour"), {QStringLiteral("lake")});
        QCOMPARE(state.value(QStringLiteral("colour")).toString(), QStringLiteral("lake"));
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("colour")), QStringLiteral("lake"));

        // Belongs to, as a caller of Milestone 1 sends it: a project is a
        // folder, made when new.
        state = call(QStringLiteral("SetBelongs"), {QStringLiteral("project"), QStringLiteral("Shuffle")});
        QCOMPARE(state.value(QStringLiteral("belongs")).toString(), QStringLiteral("project"));
        QCOMPARE(state.value(QStringLiteral("folder")).toString(), QStringLiteral("Shuffle"));
        QCOMPARE(pathOf(id), folder() + QStringLiteral("/Shuffle/") + id + QStringLiteral(".md"));
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("gooseberry")), QStringLiteral("2"));
        bool chosen = false;
        for (const QVariant &choice : asList(state.value(QStringLiteral("choices")))) {
            const QVariantMap map = asMap(choice);
            chosen |= map.value(QStringLiteral("kind")).toString() == QLatin1String("project")
                && map.value(QStringLiteral("project")).toString() == QLatin1String("Shuffle")
                && map.value(QStringLiteral("chosen")).toBool();
        }
        QVERIFY(chosen);

        // The folder and the window, as Milestone 2 sends them.
        state = call(QStringLiteral("SetFolder"), {QStringLiteral("Groceries")});
        QCOMPARE(state.value(QStringLiteral("folder")).toString(), QStringLiteral("Groceries"));
        QCOMPARE(pathOf(id), folder() + QStringLiteral("/Groceries/") + id + QStringLiteral(".md"));
        QStringList offered;
        for (const QVariant &choice : asList(state.value(QStringLiteral("folders")))) {
            offered.append(asMap(choice).value(QStringLiteral("label")).toString());
        }
        QCOMPARE(offered, (QStringList{QStringLiteral("Inbox"), QStringLiteral("Groceries"), QStringLiteral("Shuffle")}));
        state = call(QStringLiteral("SetFolder"), {QString()});
        QCOMPARE(pathOf(id), folder() + QLatin1Char('/') + id + QStringLiteral(".md"));
        state = call(QStringLiteral("SetStuck"), {QStringLiteral("shuffleforplasma.com"), QStringLiteral("org.mozilla.firefox")});
        QVERIFY(state.value(QStringLiteral("stuck")).toBool());
        QCOMPARE(state.value(QStringLiteral("belongs")).toString(), QStringLiteral("window"));
        QCOMPARE(state.value(QStringLiteral("window")).toString(), QStringLiteral("shuffleforplasma.com"));
        NoteFile file = readNote(pathOf(id));
        QCOMPARE(file.header.value(QStringLiteral("stuck")), QStringLiteral("true"));
        QCOMPARE(file.header.value(QStringLiteral("app")), QStringLiteral("org.mozilla.firefox"));
        // The note's own window is offered even with none open.
        const QVariantList windows = asList(state.value(QStringLiteral("windows")));
        QCOMPARE(windows.size(), 1);
        QVERIFY(asMap(windows.first()).value(QStringLiteral("chosen")).toBool());
        state = call(QStringLiteral("SetStuck"), {QString(), QString()});
        QVERIFY(!state.value(QStringLiteral("stuck")).toBool());
        QVERIFY(!readNote(pathOf(id)).header.contains(QStringLiteral("stuck")));
        state = call(QStringLiteral("SetFolder"), {QStringLiteral("Shuffle")});
        QCOMPARE(state.value(QStringLiteral("belongs")).toString(), QStringLiteral("project"));

        // Nonsense is refused, and changes nothing.
        QVERIFY(m_note->call(QStringLiteral("SetFolder"), QStringLiteral("a/b")).type() == QDBusMessage::ErrorMessage);
        QVERIFY(m_note->call(QStringLiteral("SetColour"), QStringLiteral("plum")).type() == QDBusMessage::ErrorMessage);
        QVERIFY(m_note->call(QStringLiteral("SetBelongs"), QStringLiteral("drawer"), QString()).type()
                == QDBusMessage::ErrorMessage);
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("colour")), QStringLiteral("lake"));

        const QVariantMap resumed = call(QStringLiteral("Start"));
        QCOMPARE(resumed.value(QStringLiteral("id")).toString(), id);
        QCOMPARE(resumed.value(QStringLiteral("text")).toString(), QStringLiteral("Flick threshold"));
    }

    // Written elsewhere while the pad is open, the note comes back as Changed.
    void changesFromElsewhereAreTold()
    {
        const QString id = call(QStringLiteral("State")).value(QStringLiteral("id")).toString();
        QSignalSpy changed(m_note.get(), SIGNAL(Changed(QVariantMap)));
        QFile file(pathOf(id));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QString content = QString::fromUtf8(file.readAll());
        file.close();
        content.replace(QLatin1String("\n---\nFlick threshold"), QLatin1String("\n---\nFlick threshold, measured"));
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write(content.toUtf8());
        file.close();
        QTRY_VERIFY_WITH_TIMEOUT(changed.count() >= 1, 5000);
        const QVariantMap state = asMap(changed.last().value(0));
        QCOMPARE(state.value(QStringLiteral("text")).toString(), QStringLiteral("Flick threshold, measured"));
    }

    // Done ends the note; the next Start begins another.
    void doneEndsTheNote()
    {
        const QString id = call(QStringLiteral("State")).value(QStringLiteral("id")).toString();
        const QVariantMap state = call(QStringLiteral("Done"));
        QVERIFY(!state.value(QStringLiteral("open")).toBool());
        QVERIFY(readNote(pathOf(id)).exists);
        const QVariantMap next = call(QStringLiteral("Start"));
        QVERIFY(next.value(QStringLiteral("open")).toBool());
        QCOMPARE(next.value(QStringLiteral("text")).toString(), QString());
        QVERIFY(next.value(QStringLiteral("id")).toString() != id);
        call(QStringLiteral("Done"));
    }

    void tuckAwayKeepsItOutOfSight()
    {
        call(QStringLiteral("Start"));
        const QString id = call(QStringLiteral("SetText"), {QStringLiteral("Groceries")}).value(QStringLiteral("id")).toString();
        const QVariantMap state = call(QStringLiteral("TuckAway"));
        QVERIFY(!state.value(QStringLiteral("open")).toBool());
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("tucked")), QStringLiteral("true"));
    }

    // Remove sends the note to the desktop's trash, and UndoRemove brings it back.
    void removeGoesToTheTrash()
    {
        call(QStringLiteral("Start"));
        const QString id = call(QStringLiteral("SetText"), {QStringLiteral("Wallpaper idea")}).value(QStringLiteral("id")).toString();
        call(QStringLiteral("Remove"));
        QVERIFY(!QFile::exists(pathOf(id)));
        const QString trashed = m_home + QStringLiteral("/share/Trash/files/") + id + QStringLiteral(".md");
        QCOMPARE(readNote(trashed).text, QStringLiteral("Wallpaper idea"));
        QVERIFY(QFile::exists(m_home + QStringLiteral("/share/Trash/info/") + id + QStringLiteral(".md.trashinfo")));
        QVERIFY(call(QStringLiteral("UndoRemove")).value(QStringLiteral("restored")).toBool());
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("Wallpaper idea"));
    }

    // All notes: the board opens as a window, and BoardShown says, with the
    // caller's token, when it has drawn.
    void boardSaysWhenItHasArrived()
    {
        QSignalSpy shown(m_note.get(), SIGNAL(BoardShown(QString)));
        const QDir notes(folder());
        const QString id = notes.entryList({QStringLiteral("*.md")}, QDir::Files).value(0).chopped(3);
        const QDBusReply<bool> accepted = m_note->call(QStringLiteral("OpenBoard"), id, QStringLiteral("token-1"));
        QVERIFY(accepted.isValid() && accepted.value());
        QTRY_VERIFY_WITH_TIMEOUT(shown.count() >= 1, 10000);
        QCOMPARE(shown.first().value(0).toString(), QStringLiteral("token-1"));
    }

    // Added in version 1 for the planner, ignorable by a caller that does
    // not know them: a reminder, from the same choices as the card's Remind,
    // and a checklist ticked line by line. Each is on disk when the call
    // returns.
    void remindersAndChecklists()
    {
        QVariantMap state = call(QStringLiteral("Start"));
        QCOMPARE(state.value(QStringLiteral("remind")).toString(), QString());
        QVERIFY(!state.value(QStringLiteral("checklist")).toBool());
        QStringList kinds;
        for (const QVariant &choice : asList(state.value(QStringLiteral("remindChoices")))) {
            const QVariantMap map = asMap(choice);
            kinds.append(map.value(QStringLiteral("kind")).toString());
            QVERIFY(!map.value(QStringLiteral("label")).toString().isEmpty());
            if (map.value(QStringLiteral("kind")) == QLatin1String("tomorrow")) {
                QCOMPARE(QDateTime::fromString(map.value(QStringLiteral("time")).toString(), Qt::ISODate),
                         QDateTime(QDate::currentDate().addDays(1), QTime(9, 0)));
            }
        }
        QVERIFY(kinds.contains(QStringLiteral("tomorrow")));
        QCOMPARE(kinds.last(), QStringLiteral("pick"));
        // Written on no window, so no "next time this opens".
        QVERIFY(!kinds.contains(QStringLiteral("opens")));

        state = call(QStringLiteral("SetText"), {QStringLiteral("Groceries\ncoffee\noats")});
        const QString id = state.value(QStringLiteral("id")).toString();
        const QDateTime tomorrow(QDate::currentDate().addDays(1), QTime(9, 0));
        const QString iso = tomorrow.toOffsetFromUtc(tomorrow.offsetFromUtc()).toString(Qt::ISODate);
        state = call(QStringLiteral("SetReminder"), {iso});
        QCOMPARE(state.value(QStringLiteral("remind")).toString(), iso);
        QVERIFY(state.value(QStringLiteral("remindLabel")).toString().startsWith(QStringLiteral("Tomorrow ")));
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("remind")), iso);

        for (const QString &wrong : {QStringLiteral("opens"), QStringLiteral("soon")}) {
            const QDBusMessage refused = m_note->call(QStringLiteral("SetReminder"), wrong);
            QCOMPARE(refused.type(), QDBusMessage::ErrorMessage);
        }
        QCOMPARE(readNote(pathOf(id)).header.value(QStringLiteral("remind")), iso);
        state = call(QStringLiteral("SetReminder"), {QString()});
        QCOMPARE(state.value(QStringLiteral("remind")).toString(), QString());
        QVERIFY(!readNote(pathOf(id)).header.contains(QStringLiteral("remind")));

        state = call(QStringLiteral("SetChecklist"), {true});
        QVERIFY(state.value(QStringLiteral("checklist")).toBool());
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("Groceries\n- [ ] coffee\n- [ ] oats"));
        const QVariantList lines = asList(state.value(QStringLiteral("lines")));
        QCOMPARE(lines.size(), 3);
        QVERIFY(!asMap(lines.at(0)).value(QStringLiteral("item")).toBool());
        QCOMPARE(asMap(lines.at(2)).value(QStringLiteral("text")).toString(), QStringLiteral("oats"));
        state = call(QStringLiteral("SetLineChecked"), {2u, true});
        QVERIFY(asMap(asList(state.value(QStringLiteral("lines"))).at(2)).value(QStringLiteral("checked")).toBool());
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("Groceries\n- [ ] coffee\n- [x] oats"));
        QCOMPARE(m_note->call(QStringLiteral("SetLineChecked"), 0u, true).type(), QDBusMessage::ErrorMessage);
        QCOMPARE(m_note->call(QStringLiteral("SetLineChecked"), 9u, true).type(), QDBusMessage::ErrorMessage);
        state = call(QStringLiteral("SetChecklist"), {false});
        QCOMPARE(readNote(pathOf(id)).text, QStringLiteral("Groceries\ncoffee\noats"));
        call(QStringLiteral("Done"));
    }

    // From Milestone 4: Find gives the notes with the words, as the board's
    // search finds them, tucked away ones included, and OpenNote opens one.
    void findLooksThroughEveryNote()
    {
        call(QStringLiteral("Start"));
        const QString id = call(QStringLiteral("SetText"), {QStringLiteral("Shopping\nbuy oat milk for the week")}).value(QStringLiteral("id")).toString();
        call(QStringLiteral("SetFolder"), {QStringLiteral("Home")});
        call(QStringLiteral("Done"));

        const auto find = [this](const QString &words, uint limit) {
            const QDBusMessage reply = m_note->call(QStringLiteral("Find"), words, limit);
            return reply.type() == QDBusMessage::ReplyMessage ? asList(reply.arguments().value(0)) : QVariantList{QStringLiteral("error")};
        };

        QVariantList found = find(QStringLiteral("OAT  milk"), 0);
        QCOMPARE(found.size(), 1);
        const QVariantMap note = asMap(found.first());
        QCOMPARE(note.value(QStringLiteral("id")).toString(), id);
        QCOMPARE(note.value(QStringLiteral("title")).toString(), QStringLiteral("Shopping"));
        QCOMPARE(note.value(QStringLiteral("excerpt")).toString(), QStringLiteral("buy oat milk for the week"));
        QCOMPARE(note.value(QStringLiteral("folder")).toString(), QStringLiteral("Home"));
        QCOMPARE(note.value(QStringLiteral("folderLabel")).toString(), QStringLiteral("Home"));
        QVERIFY(!note.value(QStringLiteral("stuck")).toBool());
        QVERIFY(!note.value(QStringLiteral("tucked")).toBool());
        QVERIFY(note.value(QStringLiteral("colourHex")).toString().startsWith(QLatin1Char('#')));

        // A match in the first line needs no excerpt; a folder's name finds its notes.
        QCOMPARE(asMap(find(QStringLiteral("shop"), 0).value(0)).value(QStringLiteral("excerpt")).toString(), QString());
        QCOMPARE(find(QStringLiteral("home"), 0).size(), 1);

        bool tucked = false;
        for (const QVariant &each : find(QStringLiteral("groceries"), 0)) {
            tucked = tucked || asMap(each).value(QStringLiteral("tucked")).toBool();
        }
        QVERIFY(tucked);

        QCOMPARE(find(QStringLiteral("no note has these words"), 0).size(), 0);
        // No words is every note, the most recently changed first.
        const QVariantList every = find(QStringLiteral("   "), 0);
        QVERIFY(every.size() > 1);
        // Notes changed in the same second may come in either order.
        QVariantMap latest;
        QString newer = asMap(every.first()).value(QStringLiteral("changed")).toString();
        for (const QVariant &each : every) {
            const QVariantMap map = asMap(each);
            const QString changed = map.value(QStringLiteral("changed")).toString();
            QVERIFY(QDateTime::fromString(changed, Qt::ISODate) <= QDateTime::fromString(newer, Qt::ISODate));
            newer = changed;
            if (map.value(QStringLiteral("id")).toString() == id) {
                latest = map;
            }
        }
        QCOMPARE(latest.value(QStringLiteral("changed")), asMap(every.first()).value(QStringLiteral("changed")));
        QCOMPARE(latest.value(QStringLiteral("remind")).toString(), QString());
        QVERIFY(!latest.value(QStringLiteral("done")).toBool());
        QVERIFY(find(QStringLiteral("e"), 0).size() > 1);
        QCOMPARE(find(QStringLiteral("e"), 1).size(), 1);

        const QDBusReply<bool> missing = m_note->call(QStringLiteral("OpenNote"), QStringLiteral("no-such-note"));
        QVERIFY(missing.isValid());
        QVERIFY(!missing.value());
        const QDBusReply<bool> opened = m_note->call(QStringLiteral("OpenNote"), id);
        QVERIFY(opened.isValid());
        QVERIFY(opened.value());
    }

    // From Notes 1.1: Edit makes a kept note the open one, for the search
    // to write on, and finishes the one open before.
    void editOpensAKeptNote()
    {
        call(QStringLiteral("Start"));
        const QString first = call(QStringLiteral("SetText"), {QStringLiteral("Bins out")}).value(QStringLiteral("id")).toString();
        call(QStringLiteral("Done"));
        call(QStringLiteral("Start"));
        const QString second = call(QStringLiteral("SetText"), {QStringLiteral("Call the vet")}).value(QStringLiteral("id")).toString();

        QVariantMap state = call(QStringLiteral("Edit"), {first});
        QCOMPARE(state.value(QStringLiteral("id")).toString(), first);
        QCOMPARE(state.value(QStringLiteral("text")).toString(), QStringLiteral("Bins out"));
        QVERIFY(QFile::exists(pathOf(second)));
        state = call(QStringLiteral("SetText"), {QStringLiteral("Bins out, recycling too")});
        QCOMPARE(readNote(pathOf(first)).text, QStringLiteral("Bins out, recycling too"));
        QCOMPARE(m_note->call(QStringLiteral("Edit"), QStringLiteral("no-such-note")).type(), QDBusMessage::ErrorMessage);
        call(QStringLiteral("Done"));
    }

    // From Notes 1.1: OpenOnCard hands a new note with the words typed, or a
    // kept one, to the card, finishing the one a search had open.
    void openOnCardHandsTheNoteToTheCard()
    {
        call(QStringLiteral("Start"));
        const QString drafted = call(QStringLiteral("SetText"), {QStringLiteral("Seed order")}).value(QStringLiteral("id")).toString();
        const QVariantMap words{{QStringLiteral("text"), QStringLiteral("Water the ferns")}, {QStringLiteral("back"), QStringLiteral("Notes")}};
        QDBusReply<bool> opened = m_note->call(QStringLiteral("OpenOnCard"), words);
        QVERIFY(opened.isValid());
        QVERIFY(opened.value());
        QVERIFY(!call(QStringLiteral("State")).value(QStringLiteral("open")).toBool());
        QCOMPARE(readNote(pathOf(drafted)).text, QStringLiteral("Seed order"));
        // The first letter keeps a note, so the words are found at once.
        const QVariantList found = asList(m_note->call(QStringLiteral("Find"), QStringLiteral("ferns"), uint(0)).arguments().value(0));
        QCOMPARE(found.size(), 1);
        QCOMPARE(asMap(found.first()).value(QStringLiteral("title")).toString(), QStringLiteral("Water the ferns"));

        opened = m_note->call(QStringLiteral("OpenOnCard"), QVariantMap{{QStringLiteral("id"), drafted}, {QStringLiteral("back"), QStringLiteral("Notes")}});
        QVERIFY(opened.isValid());
        QVERIFY(opened.value());
        opened = m_note->call(QStringLiteral("OpenOnCard"), QVariantMap{{QStringLiteral("id"), QStringLiteral("no-such-note")}});
        QVERIFY(opened.isValid());
        QVERIFY(!opened.value());
    }

    // After Notes 1.1: ToggleCard is the Capture action over the bus, so a
    // panel's button needs no launch; it finishes what a search had open.
    void toggleCardAnswersOverTheBus()
    {
        call(QStringLiteral("Start"));
        const QString drafted = call(QStringLiteral("SetText"), {QStringLiteral("Prune the apple tree")}).value(QStringLiteral("id")).toString();
        const QDBusMessage reply = m_note->call(QStringLiteral("ToggleCard"));
        QVERIFY2(reply.type() == QDBusMessage::ReplyMessage, qPrintable(reply.errorMessage()));
        QVERIFY(!call(QStringLiteral("State")).value(QStringLiteral("open")).toBool());
        QCOMPARE(readNote(pathOf(drafted)).text, QStringLiteral("Prune the apple tree"));
    }

    // After Notes 1.1: RemindOnCard hands the card a new note with its
    // reminder already set, and refuses what has no words or no time.
    void remindOnCardKeepsTheNoteWithItsReminder()
    {
        const QString due = QStringLiteral("2031-03-04T09:00:00+00:00");
        QDBusReply<bool> opened = m_note->call(QStringLiteral("RemindOnCard"),
            QVariantMap{{QStringLiteral("text"), QStringLiteral("Check the kiln")}, {QStringLiteral("remind"), due},
                {QStringLiteral("back"), QStringLiteral("Search")}});
        QVERIFY(opened.isValid());
        QVERIFY(opened.value());
        const QVariantList found = asList(m_note->call(QStringLiteral("Find"), QStringLiteral("kiln"), uint(0)).arguments().value(0));
        QCOMPARE(found.size(), 1);
        QCOMPARE(asMap(found.first()).value(QStringLiteral("title")).toString(), QStringLiteral("Check the kiln"));
        QCOMPARE(QDateTime::fromString(asMap(found.first()).value(QStringLiteral("remind")).toString(), Qt::ISODate),
            QDateTime::fromString(due, Qt::ISODate));

        opened = m_note->call(QStringLiteral("RemindOnCard"),
            QVariantMap{{QStringLiteral("text"), QStringLiteral("Glaze the bowls")}, {QStringLiteral("remind"), QStringLiteral("soon")}});
        QVERIFY(opened.isValid());
        QVERIFY(!opened.value());
        opened = m_note->call(QStringLiteral("RemindOnCard"),
            QVariantMap{{QStringLiteral("text"), QStringLiteral("  ")}, {QStringLiteral("remind"), due}});
        QVERIFY(opened.isValid());
        QVERIFY(!opened.value());
        QVERIFY(asList(m_note->call(QStringLiteral("Find"), QStringLiteral("bowls"), uint(0)).arguments().value(0)).isEmpty());
    }

    // From Notes 1.1: one note is pinned at a time, a panel is told when it
    // changes, and tucking it away unpins it.
    void pinKeepsOneNoteInSight()
    {
        QSignalSpy told(m_note.get(), SIGNAL(PinnedChanged(QVariantMap)));
        call(QStringLiteral("Start"));
        QCOMPARE(m_note->call(QStringLiteral("SetPinned"), true).type(), QDBusMessage::ErrorMessage);
        const QString first = call(QStringLiteral("SetText"), {QStringLiteral("Dentist Tuesday")}).value(QStringLiteral("id")).toString();
        QVariantMap state = call(QStringLiteral("SetPinned"), {true});
        QVERIFY(state.value(QStringLiteral("pinned")).toBool());
        QCOMPARE(readNote(pathOf(first)).header.value(QStringLiteral("pinned")), QStringLiteral("true"));
        QTRY_VERIFY_WITH_TIMEOUT(!told.isEmpty(), 5000);
        QCOMPARE(asMap(told.last().value(0)).value(QStringLiteral("id")).toString(), first);
        QCOMPARE(call(QStringLiteral("Pinned")).value(QStringLiteral("title")).toString(), QStringLiteral("Dentist Tuesday"));

        // Its words, as they change, are told.
        told.clear();
        call(QStringLiteral("SetText"), {QStringLiteral("Dentist Wednesday")});
        QTRY_VERIFY_WITH_TIMEOUT(!told.isEmpty(), 5000);
        QCOMPARE(asMap(told.last().value(0)).value(QStringLiteral("title")).toString(), QStringLiteral("Dentist Wednesday"));
        call(QStringLiteral("Done"));

        // Pinning another unpins the first, told once as the second.
        call(QStringLiteral("Start"));
        const QString second = call(QStringLiteral("SetText"), {QStringLiteral("Pick up parcel")}).value(QStringLiteral("id")).toString();
        told.clear();
        call(QStringLiteral("SetPinned"), {true});
        QTRY_VERIFY_WITH_TIMEOUT(!told.isEmpty(), 5000);
        QTest::qWait(100);
        QCOMPARE(told.count(), 1);
        QCOMPARE(asMap(told.last().value(0)).value(QStringLiteral("id")).toString(), second);
        QVERIFY(!readNote(pathOf(first)).header.contains(QStringLiteral("pinned")));
        QVERIFY(!call(QStringLiteral("Edit"), {first}).value(QStringLiteral("pinned")).toBool());
        call(QStringLiteral("Edit"), {second});

        // Tucked away, nothing is pinned.
        told.clear();
        call(QStringLiteral("TuckAway"));
        QTRY_VERIFY_WITH_TIMEOUT(!told.isEmpty(), 5000);
        QVERIFY(asMap(told.last().value(0)).isEmpty());
        QVERIFY(call(QStringLiteral("Pinned")).isEmpty());
        QVERIFY(!readNote(pathOf(second)).header.contains(QStringLiteral("pinned")));
    }

    // For the assistant's notes tool: Read gives the whole of one note and
    // changes nothing; Create keeps a new note in one call, apart from the
    // quick note open in this session, and makes no folder.
    void readAndCreateForTheAssistant()
    {
        call(QStringLiteral("Start"));
        const QString kept = call(QStringLiteral("SetText"), {QStringLiteral("Testing notes\nstep one\n\n- [ ] step two")}).value(QStringLiteral("id")).toString();
        call(QStringLiteral("SetFolder"), {QStringLiteral("Home")});
        call(QStringLiteral("Done"));
        const QByteArray before = [this, &kept] {
            QFile file(pathOf(kept));
            return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
        }();

        QVariantMap note = call(QStringLiteral("Read"), {kept});
        QCOMPARE(note.value(QStringLiteral("id")).toString(), kept);
        QCOMPARE(note.value(QStringLiteral("title")).toString(), QStringLiteral("Testing notes"));
        QCOMPARE(note.value(QStringLiteral("text")).toString(), QStringLiteral("Testing notes\nstep one\n\n- [ ] step two"));
        QCOMPARE(note.value(QStringLiteral("folder")).toString(), QStringLiteral("Home"));
        QCOMPARE(note.value(QStringLiteral("folderLabel")).toString(), QStringLiteral("Home"));
        QVERIFY(QDateTime::fromString(note.value(QStringLiteral("changed")).toString(), Qt::ISODate).isValid());
        // Read opens nothing and changes nothing.
        QVERIFY(!call(QStringLiteral("State")).value(QStringLiteral("open")).toBool());
        QFile file(pathOf(kept));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), before);
        file.close();

        // An id that is not a note's gives an empty dictionary, not an error.
        for (const QString &missing : {QStringLiteral("no-such-note"), QStringLiteral("../.gooseberry"), QString()}) {
            const QDBusMessage reply = m_note->call(QStringLiteral("Read"), missing);
            QCOMPARE(reply.type(), QDBusMessage::ReplyMessage);
            QVERIFY(asMap(reply.arguments().value(0)).isEmpty());
        }

        // A quick note open in Search, mid-sentence, stays as it is.
        const QVariantMap open = call(QStringLiteral("Start"));
        const QString drafting = call(QStringLiteral("SetText"), {QStringLiteral("Half a thought")}).value(QStringLiteral("id")).toString();
        QVERIFY(!drafting.isEmpty());
        QSignalSpy changed(m_note.get(), SIGNAL(Changed(QVariantMap)));

        // No folder is Inbox.
        QVariantMap made = call(QStringLiteral("Create"), {QStringLiteral("Ask about the lease\nbefore Friday"), QString()});
        const QString inInbox = made.value(QStringLiteral("id")).toString();
        QVERIFY2(!inInbox.isEmpty(), qPrintable(made.value(QStringLiteral("problem")).toString()));
        QVERIFY(inInbox != drafting);
        QCOMPARE(made.value(QStringLiteral("title")).toString(), QStringLiteral("Ask about the lease"));
        QVERIFY(!made.contains(QStringLiteral("problem")));
        QCOMPARE(pathOf(inInbox), folder() + QLatin1Char('/') + inInbox + QStringLiteral(".md"));
        NoteFile file1 = readNote(pathOf(inInbox));
        QVERIFY(file1.exists);
        QCOMPARE(file1.text, QStringLiteral("Ask about the lease\nbefore Friday"));
        QVERIFY(!file1.header.contains(QStringLiteral("window")));
        QCOMPARE(call(QStringLiteral("Read"), {inInbox}).value(QStringLiteral("folderLabel")).toString(), QStringLiteral("Inbox"));

        // A folder by name, in any case.
        made = call(QStringLiteral("Create"), {QStringLiteral("Seed potatoes"), QStringLiteral(" home ")});
        const QString inHome = made.value(QStringLiteral("id")).toString();
        QVERIFY2(!inHome.isEmpty(), qPrintable(made.value(QStringLiteral("problem")).toString()));
        QCOMPARE(pathOf(inHome), folder() + QStringLiteral("/Home/") + inHome + QStringLiteral(".md"));
        QCOMPARE(readNote(pathOf(inHome)).text, QStringLiteral("Seed potatoes"));
        // "Inbox" by name is Inbox too.
        made = call(QStringLiteral("Create"), {QStringLiteral("Return the drill"), QStringLiteral("Inbox")});
        QCOMPARE(call(QStringLiteral("Read"), {made.value(QStringLiteral("id")).toString()}).value(QStringLiteral("folder")).toString(), QString());

        // A folder that is not there is not made, and nothing is kept.
        const QStringList notesBefore = QDir(folder()).entryList({QStringLiteral("*.md")}, QDir::Files);
        const QStringList foldersBefore = QDir(folder()).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
        made = call(QStringLiteral("Create"), {QStringLiteral("Lost words"), QStringLiteral("Garden")});
        QVERIFY(!made.contains(QStringLiteral("id")));
        QVERIFY(!made.value(QStringLiteral("problem")).toString().isEmpty());
        // So are words that are only spaces.
        made = call(QStringLiteral("Create"), {QStringLiteral("  \n "), QString()});
        QVERIFY(!made.contains(QStringLiteral("id")));
        QVERIFY(!made.value(QStringLiteral("problem")).toString().isEmpty());
        QCOMPARE(QDir(folder()).entryList({QStringLiteral("*.md")}, QDir::Files), notesBefore);
        QCOMPARE(QDir(folder()).entryList(QDir::Dirs | QDir::NoDotAndDotDot), foldersBefore);
        QVERIFY(asList(m_note->call(QStringLiteral("Find"), QStringLiteral("Lost words"), uint(0)).arguments().value(0)).isEmpty());

        // The open quick note is the same note, with the same words, still
        // open, and was not told of a change.
        const QVariantMap state = call(QStringLiteral("State"));
        QVERIFY(state.value(QStringLiteral("open")).toBool());
        QCOMPARE(state.value(QStringLiteral("id")).toString(), drafting);
        QCOMPARE(state.value(QStringLiteral("text")).toString(), QStringLiteral("Half a thought"));
        QCOMPARE(state.value(QStringLiteral("folder")).toString(), open.value(QStringLiteral("folder")).toString());
        QCOMPARE(readNote(pathOf(drafting)).text, QStringLiteral("Half a thought"));
        QTest::qWait(100);
        QCOMPARE(changed.count(), 0);
        // Writing on goes on writing the same note.
        call(QStringLiteral("SetText"), {QStringLiteral("Half a thought, finished")});
        QCOMPARE(readNote(pathOf(drafting)).text, QStringLiteral("Half a thought, finished"));
        QCOMPARE(readNote(pathOf(inInbox)).text, QStringLiteral("Ask about the lease\nbefore Friday"));
        call(QStringLiteral("Done"));
    }

    // The tool file names only calls this interface answers, with the
    // arguments each takes, in order.
    void toolFileMatchesTheInterface()
    {
        QFile file(QStringLiteral(GOOSEBERRY_CAPABILITIES));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const QJsonObject tools = QJsonDocument::fromJson(file.readAll()).object();
        QCOMPARE(tools.value(QStringLiteral("app")).toString(), QStringLiteral("notes"));
        const QJsonObject bus = tools.value(QStringLiteral("bus")).toObject();
        QCOMPARE(bus.value(QStringLiteral("service")).toString(), Service);
        QCOMPARE(bus.value(QStringLiteral("path")).toString(), Path);
        QCOMPARE(bus.value(QStringLiteral("interface")).toString(), Interface);

        QDBusInterface introspectable(Service, Path, QStringLiteral("org.freedesktop.DBus.Introspectable"));
        const QDBusReply<QString> xml = introspectable.call(QStringLiteral("Introspect"));
        QVERIFY(xml.isValid());
        const QJsonArray list = tools.value(QStringLiteral("tools")).toArray();
        QCOMPARE(list.size(), 3);
        for (const QJsonValue &each : list) {
            const QJsonObject tool = each.toObject();
            QString signature;
            for (const QJsonValue &argument : tool.value(QStringLiteral("args")).toArray()) {
                signature += argument.toObject().value(QStringLiteral("type")).toString();
            }
            const QString method = tool.value(QStringLiteral("method")).toString();
            const QRegularExpression found(QStringLiteral("<method name=\"%1\">(.*?)</method>").arg(method),
                                           QRegularExpression::DotMatchesEverythingOption);
            const QRegularExpressionMatch match = found.match(xml.value());
            QVERIFY2(match.hasMatch(), qPrintable(method));
            QString given;
            const QRegularExpression in(QStringLiteral("<arg[^>]*type=\"([^\"]+)\"[^>]*direction=\"in\""));
            for (auto it = in.globalMatch(match.captured(1)); it.hasNext();) {
                given += it.next().captured(1);
            }
            QCOMPARE(given, signature);
        }
    }

    // Gooseberry still running and well after all of it.
    void stillRunning()
    {
        QCOMPARE(m_gooseberry.state(), QProcess::Running);
    }
};

int main(int argc, char *argv[])
{
    // Only on a bus of the test's own, as tests/CMakeLists.txt starts it.
    if (qEnvironmentVariable("GOOSEBERRY_PRIVATE_BUS") != QLatin1String("1")) {
        fputs("Runs only on the private bus its test entry starts.\n", stderr);
        return 77;
    }
    QTemporaryDir home(QDir::tempPath() + QStringLiteral("/gooseberry-bus-XXXXXX"));
    if (!home.isValid()) {
        return 1;
    }
    QCoreApplication app(argc, argv);
    QuickNoteBusTest test(home.path());
    return QTest::qExec(&test, argc, argv);
}

#include "tst_quicknote_bus.moc"
