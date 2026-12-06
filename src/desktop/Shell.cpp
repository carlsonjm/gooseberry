// SPDX-License-Identifier: GPL-2.0-or-later
#include "Shell.h"

#include "Board.h"
#include "Capture.h"
#include "ContextBar.h"
#include "NoteStore.h"
#include "Notifier.h"
#include "Planner.h"
#include "ReminderWords.h"
#include "Reminders.h"
#include "SpreadGuest.h"
#include "StuckNotes.h"
#include "WindowContext.h"
#include "Log.h"

#include <KService>
#include <KWaylandExtras>
#include <KWindowSystem>
#include <LayerShellQt/Window>

#include <QCommandLineParser>
#include <QDBusConnection>
#include <QCursor>
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QQuickItem>
#include <QScreen>
#include <QTimer>

#include <memory>

Q_LOGGING_CATEGORY(DESKTOP, "gooseberry.desktop", QtInfoMsg)

namespace Gooseberry {

namespace {
const QString Module = QStringLiteral("io.github.carlsonjm.gooseberry");
}

Shell::Shell(NoteStore *store, QQmlEngine *engine, QObject *parent)
    : QObject(parent)
    , m_store(store)
    , m_engine(engine)
    , m_capture(new Capture(store, this))
    , m_places(new Places(store, this))
    , m_notes(new PlaceNotes(store, this))
    , m_context(new WindowContext(QGuiApplication::desktopFileName(), this))
    , m_guest(new SpreadGuest(this))
    , m_planner(new Planner(store, this))
    , m_reminders(new Reminders(store, this))
    , m_notifier(new Notifier(store, m_reminders, this))
    , m_stuck(new StuckNotes(store, m_context, [this] {
        return create(QStringLiteral("StuckWindow"));
    }, this))
    , m_contextBar(new ContextBar(this))
{
    // The title bar's + starts a note stuck to its window, on the card.
    connect(m_stuck, &StuckNotes::newRequested, this, [this](const QString &window, const QString &app) {
        m_capture->startNew({window, app, m_context->current().workspace});
        setBack({});
        m_stuck->setCardOpen(true);
        raiseCard();
    });
    // A reminder tapped opens its note on the card.
    connect(m_notifier, &Notifier::openRequested, this, &Shell::openNote);
    connect(m_context, &WindowContext::documentOpened, m_reminders, &Reminders::documentOpened);
    // A timer stands still while the computer sleeps; on waking, every
    // reminder that came due meanwhile is shown at once.
    QDBusConnection::systemBus().connect(QStringLiteral("org.freedesktop.login1"), QStringLiteral("/org/freedesktop/login1"),
                                         QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("PrepareForSleep"),
                                         this, SLOT(sleeping(bool)));
    // Another guest took Spread's centre: the card closes, the note kept.
    connect(m_guest, &SpreadGuest::dismissed, this, [this] {
        qCInfo(DESKTOP) << "another guest took Spread's centre: the card goes away";
        m_capture->finish();
    });
    // A card that closes gives Spread's centre back, and the way back to
    // whoever opened it goes with it.
    connect(m_capture, &Capture::finished, this, [this] {
        qCInfo(DESKTOP) << "quick note put away";
        m_guest->end();
        setBack({});
    });
    // On the first tap, before the desktop has said which workspace is in
    // front, a card still empty takes up its folder once it does.
    connect(m_context, &WindowContext::firstReported, this, [this] {
        if (m_captureWindow && m_captureWindow->isVisible() && !m_capture->kept() && !m_capture->editing()
            && m_capture->text().isEmpty() && m_capture->window().isEmpty()) {
            m_capture->startNew(currentContext());
            qCDebug(DESKTOP) << "the empty card takes up the workspace in front";
        }
    });
    // The card stays up beside the work: another window coming to the front
    // leaves it where it is. Only in Spread, where it holds Spread's centre
    // for as long as Spread is shown, does it go with the work.
    connect(m_context, &WindowContext::workChanged, this, [this] {
        if (m_captureWindow && m_captureWindow->isVisible() && m_guest->active()) {
            qCInfo(DESKTOP) << "another window came to the front from Spread: the card goes away";
            m_capture->finish();
        }
    });
    connect(m_guest, &SpreadGuest::changed, this, &Shell::pressOnlyOnCard);
    // A session ending asks for unsaved work first.
    connect(qApp, &QGuiApplication::commitDataRequest, m_capture, &Capture::flush);
}

Shell::~Shell()
{
    delete m_captureWindow;
    delete m_boardWindow;
    for (const QPointer<QQuickWindow> &card : std::as_const(m_cards)) {
        delete card.data();
    }
}

QObject *Shell::captureObject() const
{
    return m_capture;
}

QObject *Shell::placesObject() const
{
    return m_places;
}

QObject *Shell::notesObject() const
{
    return m_notes;
}

QObject *Shell::storeObject() const
{
    return m_store;
}

QObject *Shell::guestObject() const
{
    return m_guest;
}

QObject *Shell::plannerObject() const
{
    return m_planner;
}

QObject *Shell::stuckObject() const
{
    return m_stuck;
}

QObject *Shell::contextBarObject() const
{
    return m_contextBar;
}

void Shell::sleeping(bool goingToSleep)
{
    if (!goingToSleep) {
        m_reminders->check();
    }
}

QString Shell::reminderLabel(const QDateTime &remind, bool onOpen) const
{
    return ReminderWords::label(remind, onOpen);
}

QVariantList Shell::reminderChoices() const
{
    return ReminderWords::choices(!m_capture->window().isEmpty());
}

void Shell::boardFromCard()
{
    qCInfo(DESKTOP) << "All notes: the board opens and the card goes away";
    const QString note = m_capture->noteId();
    QQuickWindow *card = m_captureWindow;
    // The board opens as Gooseberry's own window, as its entry opens it, and
    // the card goes. On Wayland the card, which has the keyboard, asks for
    // the board's turn in front first.
    if (card && card->isVisible() && KWindowSystem::isPlatformWayland()) {
        const quint32 serial = KWaylandExtras::lastInputSerial(card);
        // The board opens once, with the token or, without one in time,
        // without it; the waiter goes with the first.
        auto *waiter = new QObject(this);
        auto opened = std::make_shared<bool>(false);
        auto open = [this, note, opened, waiter](const QString &token) {
            if (*opened) {
                return;
            }
            *opened = true;
            waiter->deleteLater();
            if (!token.isEmpty()) {
                KWindowSystem::setCurrentXdgActivationToken(token);
            }
            showBoardOn(note);
        };
        connect(KWaylandExtras::self(), &KWaylandExtras::xdgActivationTokenArrived, waiter,
                [serial, open](int answered, const QString &token) {
                    if (quint32(answered) == serial) {
                        open(token);
                    }
                });
        QTimer::singleShot(500, waiter, [open] {
            open({});
        });
        KWaylandExtras::requestXdgActivationToken(card, serial, QGuiApplication::desktopFileName());
    } else {
        showBoardOn(note);
    }
    m_capture->finish();
}

void Shell::setBack(const QString &label)
{
    if (label != m_backLabel) {
        m_backLabel = label;
        Q_EMIT backLabelChanged();
    }
}

void Shell::goBack()
{
    if (m_backLabel.isEmpty()) {
        return;
    }
    Q_EMIT backRequested();
    qCInfo(DESKTOP) << "the way back was taken: the card goes away";
    m_capture->finish();
}

void Shell::handle(const QStringList &arguments)
{
    QCommandLineParser parser;
    const QCommandLineOption capture(QStringLiteral("capture"));
    const QCommandLineOption board(QStringLiteral("board"));
    const QCommandLineOption background(QStringLiteral("background"));
    parser.addOptions({capture, board, background});
    parser.parse(arguments);

    if (parser.isSet(background)) {
        // Started with the session: everything is made ready now, so the first
        // tap brings the card up without waiting.
        captureWindow();
        return;
    }
    if (parser.isSet(capture)) {
        toggleCard();
        return;
    }
    // Opening Gooseberry, from a launcher, a search or a pinned button, opens
    // the board as an ordinary window; --board says the same.
    showBoard();
}

QQuickWindow *Shell::create(const QString &name)
{
    QQmlComponent component(m_engine, Module, name);
    QObject *object = component.createWithInitialProperties({{QStringLiteral("shell"), QVariant::fromValue<QObject *>(this)}});
    auto *window = qobject_cast<QQuickWindow *>(object);
    if (!window) {
        qWarning().noquote() << "Gooseberry could not draw" << name << component.errorString();
        delete object;
    }
    return window;
}

QQuickWindow *Shell::captureWindow()
{
    if (m_captureWindow) {
        return m_captureWindow;
    }
    m_captureWindow = create(QStringLiteral("CaptureWindow"));
    if (!m_captureWindow) {
        return nullptr;
    }
    // Notes shown over a window come back once the card is gone, however it
    // went.
    connect(m_captureWindow, &QWindow::visibleChanged, this, [this](bool visible) {
        qCInfo(DESKTOP) << "quick note card" << (visible ? "shown" : "hidden")
                        << "still meant to be up:" << m_captureWindow->property("shown").toBool();
        if (!visible) {
            m_stuck->setCardOpen(false);
        } else if (m_captureWindow->screen()) {
            m_contextBar->read(m_captureWindow->screen()->name());
        }
    });
    // The compositor can place the card on another display once it is shown.
    // Where the keyboard is, so a card that goes can be told from one that
    // stays up beside the work.
    connect(m_captureWindow, &QWindow::activeChanged, this, [this] {
        if (m_captureWindow->isVisible()) {
            qCInfo(DESKTOP) << "quick note card" << (m_captureWindow->isActive() ? "has" : "gave up") << "the keyboard;"
                            << "in Spread:" << m_guest->active();
        }
    });
    connect(m_captureWindow, &QWindow::screenChanged, this, [this](QScreen *screen) {
        if (screen && m_captureWindow->isVisible()) {
            m_contextBar->read(screen->name());
        }
    });
    if (QGuiApplication::platformName().startsWith(QLatin1String("wayland"))) {
        // A surface of the desktop's own, across the whole display, with the
        // note's card centred on it; a tap on the work around the
        // card puts it away, and the windows behind are not moved. It is a
        // top-layer surface: KWin keeps the on-screen keys in the overlay
        // layer, and an overlay surface mapped after them would stack above
        // the keys and take every touch meant for them.
        auto *layer = LayerShellQt::Window::get(m_captureWindow);
        layer->setLayer(LayerShellQt::Window::LayerTop);
        layer->setAnchors({LayerShellQt::Window::AnchorTop, LayerShellQt::Window::AnchorBottom,
                           LayerShellQt::Window::AnchorLeft, LayerShellQt::Window::AnchorRight});
        // The whole display, as the desktop's search covers it, so Kadunce's
        // places for the card are taken as they are given.
        layer->setExclusiveZone(-1);
        // The keyboard goes where the person presses, so the work around the
        // card can be typed in while the card stays up (raiseCard).
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityOnDemand);
        layer->setScreenConfiguration(LayerShellQt::Window::ScreenFromCompositor);
        // KWin makes a layer surface of a scope it does not know a normal
        // window, which its open and close animation zooms from four fifths
        // with a fade and a blur. The card stands at its size from its first
        // frame, so the surface asks as a utility one, which no such
        // animation takes.
        layer->setScope(QStringLiteral("utility"));
        qCDebug(DESKTOP) << "card on the desktop's own surface";
    } else {
        m_captureWindow->setFlags(Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::Tool);
    }
    // Presses land on the card alone; around it they reach the work.
    if (auto *card = m_captureWindow->property("card").value<QQuickItem *>()) {
        for (auto change : {&QQuickItem::xChanged, &QQuickItem::yChanged, &QQuickItem::widthChanged, &QQuickItem::heightChanged}) {
            connect(card, change, this, &Shell::pressOnlyOnCard);
        }
    }
    pressOnlyOnCard();
    return m_captureWindow;
}

void Shell::pressOnlyOnCard()
{
    if (!m_captureWindow || m_guest->active()) {
        // In Spread the guest keeps presses to the place Kadunce gave.
        return;
    }
    auto *card = m_captureWindow->property("card").value<QQuickItem *>();
    if (!card) {
        return;
    }
    // The card stands straight on the window's content, so its own place is
    // its place on the window; the few pixels it rises as it fades in are
    // not followed.
    const QRect rect(qRound(card->x()), qRound(card->y()), qRound(card->width()), qRound(card->height()));
    // An empty mask would take every press; one pixel in the corner takes
    // none that matter.
    m_captureWindow->setMask(rect.isEmpty() ? QRegion(0, 0, 1, 1) : QRegion(rect));
}

QQuickWindow *Shell::boardWindow()
{
    if (!m_boardWindow) {
        m_boardWindow = create(QStringLiteral("BoardWindow"));
    }
    return m_boardWindow;
}

void Shell::raiseCard()
{
    QQuickWindow *window = captureWindow();
    if (!window) {
        return;
    }
    if (!window->isVisible()) {
        // In Kadunce's Spread the card holds its centre, on Kadunce's display.
        const bool guest = m_guest->begin(window);
        if (QGuiApplication::platformName().startsWith(QLatin1String("wayland"))) {
            auto *layer = LayerShellQt::Window::get(window);
            layer->setScreenConfiguration(guest ? LayerShellQt::Window::ScreenFromQWindow : LayerShellQt::Window::ScreenFromCompositor);
            // In Spread the card keeps the keyboard, as Spread's centre does;
            // beside the work, the keyboard follows the person's press.
            layer->setKeyboardInteractivity(guest ? LayerShellQt::Window::KeyboardInteractivityExclusive
                                                  : LayerShellQt::Window::KeyboardInteractivityOnDemand);
        }
        pressOnlyOnCard();
    }
    if (!QGuiApplication::platformName().startsWith(QLatin1String("wayland"))) {
        QScreen *screen = QGuiApplication::screenAt(QCursor::pos());
        if (!screen) {
            screen = QGuiApplication::primaryScreen();
        }
        if (screen) {
            window->setGeometry(screen->availableGeometry());
        }
    }
    QMetaObject::invokeMethod(window, "open");
    if (DESKTOP().isDebugEnabled()) {
        QTimer::singleShot(800, window, [window] {
            qCDebug(DESKTOP) << "card shown:" << window->isVisible() << "has the keyboard:" << window->isActive()
                             << "focus on:" << (window->activeFocusItem() ? window->activeFocusItem()->metaObject()->className() : "nothing")
                             << "size:" << window->size();
        });
    }
}

void Shell::toggleCard()
{
    // The card stays up while the work goes on, so its button is also the
    // way back to it: up and not in use, it comes forward with the note as it
    // was; in use, the button puts it away.
    if (m_captureWindow && m_captureWindow->isVisible() && m_captureWindow->property("shown").toBool()) {
        if (m_captureWindow->isActive()) {
            qCInfo(DESKTOP) << "the button again, on the card in use: the card goes away";
            m_capture->finish();
        } else {
            qCInfo(DESKTOP) << "the button again, from the work: the card comes forward";
            raiseCard();
        }
        return;
    }
    showCapture();
}

void Shell::showCapture()
{
    showCaptureWith(QString());
}

void Shell::showCaptureWith(const QString &text, const QString &back, const QDateTime &remind)
{
    const CaptureContext context = currentContext();
    qCDebug(DESKTOP) << "capture: workspace" << context.workspace;
    m_capture->startNew(context);
    // After the note before has been finished, which takes its way back.
    setBack(back);
    if (!text.isEmpty()) {
        m_capture->setText(text);
        // Only a kept note carries a reminder, and words are what keep it.
        m_capture->setRemindAt(remind);
    }
    raiseCard();
}

void Shell::openNote(const QString &id)
{
    openNoteWith(id, {});
}

bool Shell::openNoteWith(const QString &id, const QString &back)
{
    // A note open as a Card is written there; its window comes forward.
    if (m_cards.value(id)) {
        openCardOn(id);
        return true;
    }
    if (!m_capture->open(id)) {
        return false;
    }
    setBack(back);
    raiseCard();
    return true;
}

void Shell::openAsCard()
{
    // Any note pops out, written on or not yet: one not yet kept is kept
    // now, so nothing has to be stuck or typed first.
    const bool fresh = !m_capture->kept();
    const QString id = m_capture->handOver();
    if (id.isEmpty()) {
        return;
    }
    qCInfo(DESKTOP) << "quick note opened as a Card: the card goes away";
    m_capture->finish();
    openCardOn(id);
    if (fresh) {
        if (QQuickWindow *card = m_cards.value(id)) {
            if (auto *capture = card->property("capture").value<Capture *>()) {
                capture->takeOverFresh();
            }
        }
    }
}

void Shell::openStuckAsCard(const QString &id)
{
    qCInfo(DESKTOP) << "a note over a window opened as a Card";
    m_stuck->stopWriting();
    openCardOn(id);
}

void Shell::openCardOn(const QString &id)
{
    QPointer<QQuickWindow> window = m_cards.value(id);
    if (!window) {
        // Its own writing, on the same note file the quick card writes.
        auto *capture = new Capture(m_store);
        if (!capture->open(id)) {
            delete capture;
            return;
        }
        QQmlComponent component(m_engine, Module, QStringLiteral("NoteWindow"));
        QObject *object = component.createWithInitialProperties({
            {QStringLiteral("shell"), QVariant::fromValue<QObject *>(this)},
            {QStringLiteral("capture"), QVariant::fromValue<QObject *>(capture)},
        });
        window = qobject_cast<QQuickWindow *>(object);
        if (!window) {
            qWarning().noquote() << "Gooseberry could not draw NoteWindow" << component.errorString();
            delete object;
            delete capture;
            return;
        }
        capture->setParent(window);
        connect(qApp, &QGuiApplication::commitDataRequest, capture, &Capture::flush);
        m_cards.insert(id, window);
        m_stuck->setOpenAsCards(m_cards.keys());
    }
    window->show();
    window->raise();
    window->requestActivate();
    KWindowSystem::activateWindow(window);
}

QString Shell::cardNote(QObject *card) const
{
    for (auto it = m_cards.cbegin(); it != m_cards.cend(); ++it) {
        if (it.value() && it.value() == card) {
            return it.key();
        }
    }
    return {};
}

void Shell::cardClosed(QObject *card)
{
    const QString id = cardNote(card);
    if (id.isEmpty()) {
        return;
    }
    QPointer<QQuickWindow> window = m_cards.take(id);
    m_stuck->setOpenAsCards(m_cards.keys());
    if (auto *capture = window->property("capture").value<Capture *>()) {
        capture->letGo();
    }
    window->hide();
    window->deleteLater();
}

void Shell::backToQuickNote(QObject *card)
{
    const QString id = cardNote(card);
    if (id.isEmpty()) {
        return;
    }
    qCInfo(DESKTOP) << "Card back to the quick note";
    cardClosed(card);
    if (!m_store->note(id)) {
        // A note popped out before its first letter and left empty: back on
        // the quick card as a new note, the empty one let go.
        newNoteIn({});
        return;
    }
    openNoteWith(id, {});
}

void Shell::newNoteIn(const QString &placeKey)
{
    setBack({});
    m_capture->startNewIn(placeKey);
    raiseCard();
}

CaptureContext Shell::currentContext() const
{
    // A new note is stuck to nothing: sticking it to a window is the
    // person's own choice, with Stick to, or the + on a window's notes.
    CaptureContext context = m_context->current();
    context.window.clear();
    context.app.clear();
    return context;
}

QVariantList Shell::openWindows() const
{
    return m_context->openWindows();
}

QString Shell::currentWorkspace() const
{
    return m_context->current().workspace;
}

QString Shell::applicationName() const
{
    if (const auto service = KService::serviceByDesktopName(QGuiApplication::desktopFileName())) {
        if (!service->name().isEmpty()) {
            return service->name();
        }
    }
    return QGuiApplication::applicationDisplayName();
}

void Shell::showBoard()
{
    showBoardOn({});
}

void Shell::showBoardOn(const QString &noteId)
{
    QQuickWindow *window = boardWindow();
    if (!window) {
        return;
    }
    QString place;
    if (const auto note = m_store->note(noteId)) {
        place = note->tucked ? QStringLiteral("tucked") : note->placeKey();
    }
    // The first frame drawn after this request is the board having arrived;
    // a frame is asked for, so one comes even when nothing on it changes.
    connect(window, &QQuickWindow::frameSwapped, this, &Shell::boardShown, Qt::SingleShotConnection);
    QMetaObject::invokeMethod(window, "present", Q_ARG(QVariant, place));
    window->update();
    // The launcher's activation token, handed over with this start, lets the
    // board come to the front rather than wait behind the window in use.
    KWindowSystem::updateStartupId(window);
    KWindowSystem::activateWindow(window);
}

} // namespace Gooseberry
