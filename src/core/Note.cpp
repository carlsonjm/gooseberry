// SPDX-License-Identifier: GPL-2.0-or-later
#include "Note.h"

#include <KLocalizedString>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStringList>

#include <algorithm>

namespace Gooseberry {

namespace {

struct Colour {
    const char *name;
    const char *hex;
};

// The mock-up's five note colours, in the order the quick-note card offers them.
constexpr Colour Colours[] = {
    {"butter", "#F2D98A"},
    {"rhyolite", "#E8B4A8"},
    {"lake", "#9ED6CB"},
    {"lichen", "#C9D89A"},
    {"stone", "#D9D4CC"},
};

const QStringList KnownKeys = {
    QStringLiteral("gooseberry"), QStringLiteral("created"), QStringLiteral("changed"),
    QStringLiteral("colour"), QStringLiteral("stuck"), QStringLiteral("window"),
    QStringLiteral("app"), QStringLiteral("workspace"), QStringLiteral("place"), QStringLiteral("size"),
    QStringLiteral("tucked"), QStringLiteral("pinned"), QStringLiteral("remind"), QStringLiteral("reminded"), QStringLiteral("done"),
};

const QString OnOpen = QStringLiteral("opens");
// Keys of the first format that the second replaced: read, never written.
const QString Belongs = QStringLiteral("belongs");
const QString Project = QStringLiteral("project");

QString quotedText(const QString &value)
{
    QString flat = value;
    flat.replace(QLatin1Char('\r'), QLatin1Char(' ')).replace(QLatin1Char('\n'), QLatin1Char(' '));
    flat.replace(QLatin1Char('\\'), QLatin1String("\\\\")).replace(QLatin1Char('"'), QLatin1String("\\\""));
    return QLatin1Char('"') + flat + QLatin1Char('"');
}

QString unquotedText(const QString &raw)
{
    const QString value = raw.trimmed();
    if (value.size() >= 2 && value.startsWith(QLatin1Char('\'')) && value.endsWith(QLatin1Char('\''))) {
        return value.mid(1, value.size() - 2).replace(QLatin1String("''"), QLatin1String("'"));
    }
    if (value.size() < 2 || !value.startsWith(QLatin1Char('"')) || !value.endsWith(QLatin1Char('"'))) {
        return value;
    }
    QString out;
    out.reserve(value.size());
    for (qsizetype i = 1; i < value.size() - 1; ++i) {
        const QChar c = value.at(i);
        if (c == QLatin1Char('\\') && i + 1 < value.size() - 1) {
            const QChar next = value.at(++i);
            out += next == QLatin1Char('n') ? QChar(QLatin1Char(' ')) : next;
        } else {
            out += c;
        }
    }
    return out;
}

QString timeText(const QDateTime &time)
{
    return time.toOffsetFromUtc(time.offsetFromUtc()).toString(Qt::ISODate);
}

} // namespace

QString inboxLabel()
{
    return i18nc("@title the folder that holds loose notes", "Inbox");
}

QString headerQuoted(const QString &value)
{
    return quotedText(value);
}

QString headerUnquoted(const QString &raw)
{
    return unquotedText(raw);
}

QString Note::title() const
{
    static const QRegularExpression markers(QStringLiteral(R"(^\s*(#+\s*|[-*+]\s+(\[[ xX]\]\s*)?|\d+[.)]\s+|>\s*)*)"));
    const auto lines = QStringView(text).split(QLatin1Char('\n'));
    for (const auto &line : lines) {
        QString plain = line.toString();
        plain.remove(markers);
        plain = plain.trimmed();
        if (!plain.isEmpty()) {
            return plain;
        }
    }
    return {};
}

QString Note::placeLabel() const
{
    return folder.isEmpty() ? inboxLabel() : folder;
}

QString Note::placeKey() const
{
    return folder.isEmpty() ? QStringLiteral("inbox") : QStringLiteral("folder:") + folder;
}

QString Note::stuckKey() const
{
    return isStuck() ? QStringLiteral("window:") + window : QString();
}

QString Note::whereLabel() const
{
    return isStuck() ? window : placeLabel();
}

QByteArray Note::serialize() const
{
    QString out;
    out += QLatin1String("---\n");
    out += QStringLiteral("gooseberry: %1\n").arg(format);
    out += QStringLiteral("created: %1\n").arg(timeText(created));
    out += QStringLiteral("changed: %1\n").arg(timeText(changed));
    out += QStringLiteral("colour: %1\n").arg(colour);
    if (stuck) {
        out += QStringLiteral("stuck: true\n");
    }
    if (!window.isEmpty()) {
        out += QStringLiteral("window: %1\n").arg(quotedText(window));
    }
    if (!app.isEmpty()) {
        out += QStringLiteral("app: %1\n").arg(quotedText(app));
    }
    if (!workspace.isEmpty()) {
        out += QStringLiteral("workspace: %1\n").arg(quotedText(workspace));
    }
    if (hasPlace()) {
        out += QStringLiteral("place: %1 %2\n").arg(place.x(), 0, 'f', 3).arg(place.y(), 0, 'f', 3);
    }
    if (hasSize()) {
        out += QStringLiteral("size: %1 %2\n").arg(qRound(size.width())).arg(qRound(size.height()));
    }
    out += QStringLiteral("tucked: %1\n").arg(tucked ? QStringLiteral("true") : QStringLiteral("false"));
    if (pinned) {
        out += QStringLiteral("pinned: true\n");
    }
    if (remind.isValid()) {
        out += QStringLiteral("remind: %1\n").arg(timeText(remind));
    } else if (remindOnOpen) {
        out += QStringLiteral("remind: %1\n").arg(OnOpen);
    }
    if (reminded.isValid()) {
        out += QStringLiteral("reminded: %1\n").arg(timeText(reminded));
    }
    if (done.isValid()) {
        out += QStringLiteral("done: %1\n").arg(timeText(done));
    }
    for (const auto &[key, value] : extra) {
        // A line kept as written has no key of its own.
        out += key.isEmpty() ? value : key + QLatin1String(": ") + value;
        out += QLatin1Char('\n');
    }
    out += QLatin1String("---\n");
    out += text;
    return out.toUtf8();
}

Note Note::parse(const QByteArray &bytes, const QString &id, const QDateTime &fallbackTime)
{
    Note note;
    note.id = id;
    note.created = fallbackTime;
    note.changed = fallbackTime;

    QString content = QString::fromUtf8(bytes);
    content.replace(QLatin1String("\r\n"), QLatin1String("\n"));
    if (content.startsWith(QChar(0xFEFF))) {
        content.remove(0, 1);
    }

    if (!content.startsWith(QLatin1String("---\n"))) {
        note.text = content;
        return note;
    }
    const qsizetype end = content.indexOf(QLatin1String("\n---"), 3);
    const bool closes = end >= 0
        && (end + 4 == content.size() || content.at(end + 4) == QLatin1Char('\n'));
    if (!closes) {
        // An opening rule with no closing one is text, not a header.
        note.text = content;
        return note;
    }

    const QString header = content.mid(4, end - 4 + 1);
    const auto headerLines = QStringView(header).split(QLatin1Char('\n'));
    // Only a block that names Gooseberry's format is Gooseberry's header.
    // Another program's front matter, or a note that opens with a rule, is
    // the note's text, kept whole; Gooseberry's own header goes above it the
    // first time the note changes.
    const bool ours = std::any_of(headerLines.cbegin(), headerLines.cend(), [](QStringView line) {
        return line.startsWith(QLatin1String("gooseberry:"));
    });
    if (!ours) {
        note.text = content;
        return note;
    }
    note.text = content.mid(qMin(content.size(), end + 5));

    QString belongs;
    for (const auto &rawLine : headerLines) {
        const QString line = rawLine.toString();
        if (line.trimmed().isEmpty()) {
            continue;
        }
        const qsizetype colon = line.indexOf(QLatin1Char(':'));
        if (colon <= 0 || line.front().isSpace() || line.startsWith(QLatin1Char('#'))) {
            // A comment, an indented line or anything else that is not a
            // key of its own is kept as it was written, in its place among
            // the keys this version does not know.
            note.extra.append({QString(), line});
            continue;
        }
        const QString key = line.left(colon).trimmed();
        const QString raw = line.mid(colon + 1).trimmed();
        const QString value = unquotedText(raw);
        if (key == Belongs) {
            belongs = value;
        } else if (key == Project) {
            note.formerProject = value.simplified();
        } else if (!KnownKeys.contains(key)) {
            note.extra.append({key, raw});
        } else if (key == QLatin1String("gooseberry")) {
            bool ok = false;
            const int format = value.toInt(&ok);
            note.format = ok ? format : NoteFormat;
        } else if (key == QLatin1String("created")) {
            const auto time = QDateTime::fromString(value, Qt::ISODate);
            if (time.isValid()) {
                note.created = time;
            }
        } else if (key == QLatin1String("changed")) {
            const auto time = QDateTime::fromString(value, Qt::ISODate);
            if (time.isValid()) {
                note.changed = time;
            }
        } else if (key == QLatin1String("colour")) {
            note.colour = value;
        } else if (key == QLatin1String("stuck")) {
            note.stuck = value == QLatin1String("true");
        } else if (key == QLatin1String("window")) {
            note.window = value;
        } else if (key == QLatin1String("app")) {
            note.app = value;
        } else if (key == QLatin1String("workspace")) {
            note.workspace = value;
        } else if (key == QLatin1String("place")) {
            // Two fractions from 0 to 1; anything else is kept as written
            // and the note is placed as one never placed.
            const QStringList parts = value.split(QLatin1Char(' '), Qt::SkipEmptyParts);
            bool okX = false;
            bool okY = false;
            const double x = parts.size() == 2 ? parts.at(0).toDouble(&okX) : -1;
            const double y = parts.size() == 2 ? parts.at(1).toDouble(&okY) : -1;
            if (okX && okY && x >= 0 && x <= 1 && y >= 0 && y <= 1) {
                note.place = QPointF(x, y);
            } else {
                note.extra.append({key, raw});
            }
        } else if (key == QLatin1String("size")) {
            // Two whole numbers of pixels, width then height, within what a
            // note is kept at; anything else is kept as written and the note
            // is drawn at the size every note starts at.
            const QStringList parts = value.split(QLatin1Char(' '), Qt::SkipEmptyParts);
            bool okW = false;
            bool okH = false;
            const int w = parts.size() == 2 ? parts.at(0).toInt(&okW) : 0;
            const int h = parts.size() == 2 ? parts.at(1).toInt(&okH) : 0;
            if (okW && okH && w >= SmallestSide && w <= LargestSide && h >= SmallestSide && h <= LargestSide) {
                note.size = QSizeF(w, h);
            } else {
                note.extra.append({key, raw});
            }
        } else if (key == QLatin1String("tucked")) {
            note.tucked = value == QLatin1String("true");
        } else if (key == QLatin1String("pinned")) {
            note.pinned = value == QLatin1String("true");
        } else if (key == QLatin1String("remind")) {
            if (value == OnOpen) {
                note.remindOnOpen = true;
            } else {
                const auto time = QDateTime::fromString(value, Qt::ISODate);
                if (time.isValid()) {
                    note.remind = time;
                } else {
                    // A reminder this version cannot read is kept as written.
                    note.extra.append({key, raw});
                }
            }
        } else if (key == QLatin1String("reminded")) {
            note.reminded = QDateTime::fromString(value, Qt::ISODate);
        } else if (key == QLatin1String("done")) {
            note.done = QDateTime::fromString(value, Qt::ISODate);
        }
    }
    if (note.format < 2) {
        // The first format's one Belongs to answer becomes the two of the
        // second: a note that belonged to its window is stuck to it, and one
        // that belonged to a project is kept in that project's folder.
        note.stuck = belongs == QLatin1String("window") && !note.window.isEmpty();
        if (belongs != Project) {
            note.formerProject.clear();
        }
    } else {
        // Keys the second format no longer has are kept as written.
        if (!belongs.isEmpty()) {
            note.extra.append({Belongs, belongs});
        }
        if (!note.formerProject.isEmpty()) {
            note.extra.append({Project, headerQuoted(note.formerProject)});
            note.formerProject.clear();
        }
    }
    return note;
}

QString documentName(const QString &windowTitle, const QString &appName)
{
    QString title = windowTitle.simplified();
    // KDE and many other programs end a title with " — Application"; the
    // long dash is trimmed whatever the application is called. A plain
    // hyphen is trimmed only before the application's own name, since
    // documents use hyphens too.
    static const QStringList dashes = {QStringLiteral(" — "), QStringLiteral(" – ")};
    bool trimmed = false;
    for (const auto &dash : dashes) {
        const qsizetype at = title.lastIndexOf(dash);
        if (at > 0) {
            title = title.left(at).trimmed();
            trimmed = true;
            break;
        }
    }
    const qsizetype hyphen = title.lastIndexOf(QLatin1String(" - "));
    if (!trimmed && hyphen > 0 && !appName.isEmpty()
        && title.mid(hyphen + 3).trimmed().contains(appName, Qt::CaseInsensitive)) {
        title = title.left(hyphen).trimmed();
    }
    static const QRegularExpression modified(QStringLiteral(R"(^\*\s*|\s*(\*|\[modified\]|\(modified\)|●)$)"));
    title.remove(modified);
    title = title.trimmed();
    return title.isEmpty() ? appName : title;
}

QStringList colourNames()
{
    QStringList names;
    for (const auto &colour : Colours) {
        names.append(QString::fromLatin1(colour.name));
    }
    return names;
}

namespace {

bool isHex(const QString &name)
{
    static const QRegularExpression hex(QStringLiteral("^#[0-9A-Fa-f]{6}$"));
    return hex.match(name).hasMatch();
}

QString ownColoursFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/gooseberry/colours");
}

} // namespace

bool isColour(const QString &name)
{
    return isHex(name) || colourNames().contains(name);
}

namespace {

QString paletteFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + QStringLiteral("/gooseberry/palette");
}

QString &accent()
{
    static QString value = QStringLiteral("#3DAEE9");
    return value;
}

} // namespace

QStringList noteColours()
{
    QStringList colours;
    auto add = [&colours](const QString &raw) {
        const QString entry = isHex(raw.trimmed()) ? raw.trimmed().toUpper() : raw.trimmed();
        if (isColour(entry) && !colours.contains(entry)) {
            colours.append(entry);
        }
    };
    QFile file(paletteFile());
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QStringList lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            add(line);
        }
    } else {
        // Never arranged: the five, then any made before the list was one.
        for (const QString &name : colourNames()) {
            add(name);
        }
        QFile made(ownColoursFile());
        if (made.open(QIODevice::ReadOnly | QIODevice::Text)) {
            const QStringList lines = QString::fromUtf8(made.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                add(line);
            }
        }
    }
    while (colours.size() > ColoursKept) {
        colours.removeLast();
    }
    return colours;
}

void setNoteColours(const QStringList &colours)
{
    QStringList kept;
    for (const QString &raw : colours) {
        const QString entry = isHex(raw) ? raw.toUpper() : raw;
        if (isColour(entry) && !kept.contains(entry)) {
            kept.append(entry);
        }
    }
    while (kept.size() > ColoursKept) {
        kept.removeLast();
    }
    const QString path = paletteFile();
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        return;
    }
    file.write(kept.join(QLatin1Char('\n')).toUtf8());
    file.write("\n");
    file.commit();
}

void keepOwnColour(const QString &hex)
{
    if (!isHex(hex)) {
        return;
    }
    QStringList colours = noteColours();
    if (!colours.contains(hex.toUpper())) {
        // A full list gives up its last colour to the new one.
        if (colours.size() >= ColoursKept) {
            colours.removeLast();
        }
        colours.append(hex.toUpper());
        setNoteColours(colours);
    }
}

void forgetOwnColour(const QString &colour)
{
    QStringList colours = noteColours();
    const QString entry = isHex(colour) ? colour.toUpper() : colour;
    if (colours.removeAll(entry) > 0) {
        setNoteColours(colours);
    }
}

void moveColour(int from, int to)
{
    QStringList colours = noteColours();
    if (from < 0 || from >= colours.size() || colours.isEmpty()) {
        return;
    }
    to = qBound(0, to, int(colours.size()) - 1);
    if (from == to) {
        return;
    }
    colours.move(from, to);
    setNoteColours(colours);
}

void setAccentColour(const QString &hex)
{
    if (isHex(hex)) {
        accent() = hex.toUpper();
    }
}

QString accentColour()
{
    return accent();
}

QString newNoteColour()
{
    const QStringList colours = noteColours();
    return colours.isEmpty() ? accentColour() : colours.constFirst();
}

QString colourHex(const QString &name)
{
    if (isHex(name)) {
        return name.toUpper();
    }
    for (const auto &colour : Colours) {
        if (name == QLatin1String(colour.name)) {
            return QString::fromLatin1(colour.hex);
        }
    }
    return QString::fromLatin1(Colours[0].hex);
}

} // namespace Gooseberry
