#include "visualsource.hpp"

#include <qcoreevent.h>
#include <qlist.h>
#include <qmimedatabase.h>
#include <qquickwindow.h>
#include <qscopeguard.h>
#include <qvideosink.h>

#include <algorithm>

#include "imagecache.hpp"
#include "ktxencoder.hpp"

namespace caelestia::shell::multimedia {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int k_maxConcurrentPreviews = 2;
QList<QPointer<VisualSource>> s_previewQueue;
int s_activePreviews = 0;

} // namespace

VisualSource::VisualSource(QObject* parent)
    : QObject(parent) {
    m_previewTimeout.setSingleShot(true);
    m_previewTimeout.setInterval(6000);
    QObject::connect(&m_previewTimeout, &QTimer::timeout, this, [this] {
        if (m_holdingPreviewSlot && !m_playing) {
            unload();
            releasePreviewSlot();
        }
    });

    QObject::connect(
        ImageCache::instance(), &ImageCache::stored, this, [this](const QString& key, const QUrl& path) {
            if (m_type == Type::Live && !m_key.isEmpty() && key == m_key) {
                m_preview = path;
                if (!m_playing && m_position == 0) {
                    setImagePath(path);
                    setVideoReady(false);
                    updateNeedsVideoOutput();
                }
            }
        });
}

VisualSource::~VisualSource() {
    dequeuePreview(this);
    releasePreviewSlot();
    QObject::disconnect(m_sinkConn);
    unload();
    m_player.reset();
}

void VisualSource::enqueuePreview(VisualSource* src) {
    if (!src)
        return;
    for (const auto& entry : std::as_const(s_previewQueue)) {
        if (entry == src)
            return;
    }
    s_previewQueue.append(src);
    pumpPreviewQueue();
}

void VisualSource::dequeuePreview(VisualSource* src) {
    s_previewQueue.removeIf([src](const QPointer<VisualSource>& entry) {
        return !entry || entry == src;
    });
}

void VisualSource::pumpPreviewQueue() {
    while (s_activePreviews < k_maxConcurrentPreviews && !s_previewQueue.isEmpty()) {
        auto* src = s_previewQueue.takeFirst().data();
        if (!src || src->m_holdingPreviewSlot || src->m_playing)
            continue;
        if (src->m_type != Type::Live || !src->m_preview.isEmpty())
            continue;

        src->m_holdingPreviewSlot = true;
        ++s_activePreviews;
        src->syncPlayer();
    }
}

void VisualSource::releasePreviewSlot() {
    if (!m_holdingPreviewSlot)
        return;

    m_holdingPreviewSlot = false;
    m_previewTimeout.stop();
    s_activePreviews = std::max(0, s_activePreviews - 1);
    updateNeedsVideoOutput();
    pumpPreviewQueue();
}

void VisualSource::ensurePlayer() {
    if (m_player)
        return;

    m_player = std::make_unique<QMediaPlayer>(this);
    m_player->setLoops(QMediaPlayer::Infinite);
    QObject::connect(m_player.get(), &QMediaPlayer::mediaStatusChanged, this, &VisualSource::onMediaStatusChanged);
    QObject::connect(
        m_player.get(), &QMediaPlayer::errorOccurred, this, [this](QMediaPlayer::Error, const QString&) {
            m_loading = false;
            unload();
            releasePreviewSlot();
            updateNeedsVideoOutput();
        });

    if (m_videoOutput) {
        m_player->setVideoOutput(m_videoOutput);
        if (const auto* sink = m_player->videoSink()) {
            m_sinkConn = QObject::connect(
                sink, &QVideoSink::videoFrameChanged, this,
                [this](const QVideoFrame& frame) {
                    if (!frame.isValid())
                        return;

                    QMetaObject::invokeMethod(
                        this,
                        [this, frame, generation = m_generation.load()] {
                            if (generation == m_generation && m_type == Type::Live)
                                onVideoFrame(frame);
                        },
                        Qt::QueuedConnection);
                },
                Qt::DirectConnection);
        }
    }
}

bool VisualSource::needsVideoOutput() const {
    return m_needsVideoOutput;
}

void VisualSource::updateNeedsVideoOutput() {
    const bool needed =
        m_type == Type::Live && (m_playing || m_holdingPreviewSlot || (m_videoReady && m_imagePath.isEmpty()));
    if (m_needsVideoOutput == needed)
        return;

    m_needsVideoOutput = needed;
    emit needsVideoOutputChanged();
}

VisualSource::Type VisualSource::type() const {
    return m_type;
}

bool VisualSource::videoReady() const {
    return m_videoReady;
}

QSize VisualSource::sourceSize() const {
    return m_sourceSize;
}

QRectF VisualSource::imageRect() const {
    return m_imageRect;
}

QUrl VisualSource::imagePath() const {
    return m_imagePath;
}

QString VisualSource::source() const {
    return m_source;
}

void VisualSource::setSource(const QString& source) {
    if (m_source == source)
        return;

    m_source = source;
    emit sourceChanged();

    const auto path = localPath();
    const auto provider = QUrl(m_source).scheme() == u"image"_s;
    const auto mime = path.isEmpty() || provider ? QString() : QMimeDatabase().mimeTypeForFile(path).name();
    // We don't use the mime type for svg checking because Qt doesn't.
    // See QQuickPixmap::isScalableImageFormat.
    const auto prettyPath = QUrl(m_source).path(QUrl::PrettyDecoded);
    m_scalable =
        provider || prettyPath.endsWith(u"svg"_s) || prettyPath.endsWith(u"svgz"_s) || prettyPath.endsWith(u"pdf"_s);

    if (mime.startsWith(u"video/"_s))
        setType(Type::Live);
    else if (provider || mime.startsWith(u"image/"_s) || mime == u"application/pdf"_s)
        setType(Type::Still);
    else
        setType(Type::Unknown);

    ++m_generation;
    setVideoReady(false);
    m_key.clear();
    m_textureSize = {};
    m_preview.clear();
    m_position = 0;
    refresh();
    syncPlayer();
}

bool VisualSource::playing() const {
    return m_playing;
}

void VisualSource::setPlaying(bool playing) {
    if (m_playing == playing)
        return;

    m_playing = playing;
    emit playingChanged();
    syncPlayer();
}

VisualSource::FillMode VisualSource::fillMode() const {
    return m_fillMode;
}

void VisualSource::setFillMode(FillMode fillMode) {
    if (m_fillMode == fillMode)
        return;

    m_fillMode = fillMode;
    emit fillModeChanged();
    refresh();
}

QObject* VisualSource::videoOutput() const {
    return m_videoOutput;
}

void VisualSource::setVideoOutput(QObject* videoOutput) {
    if (m_videoOutput == videoOutput)
        return;

    QObject::disconnect(m_sinkConn);
    m_videoOutput = videoOutput;
    emit videoOutputChanged();

    if (m_player) {
        m_player->setVideoOutput(m_videoOutput);
        if (const auto* sink = m_player->videoSink())
            m_sinkConn = QObject::connect(
                sink, &QVideoSink::videoFrameChanged, this,
                [this](const QVideoFrame& frame) {
                    if (!frame.isValid())
                        return;

                    QMetaObject::invokeMethod(
                        this,
                        [this, frame, generation = m_generation.load()] {
                            if (generation == m_generation && m_type == Type::Live)
                                onVideoFrame(frame);
                        },
                        Qt::QueuedConnection);
                },
                Qt::DirectConnection);
    }

    if (m_videoOutput)
        syncPlayer();
    else if (!m_needsVideoOutput && m_player && m_player->source().isEmpty())
        m_player.reset();
}

QQuickItem* VisualSource::sizeSource() const {
    return m_sizeSource;
}

void VisualSource::setSizeSource(QQuickItem* sizeSource) {
    if (m_sizeSource == sizeSource)
        return;

    if (m_sizeSource)
        QObject::disconnect(m_sizeSource, nullptr, this, nullptr);

    m_sizeSource = sizeSource;
    emit sizeSourceChanged();

    if (m_sizeSource) {
        QObject::connect(m_sizeSource, &QQuickItem::widthChanged, this, &VisualSource::refresh);
        QObject::connect(m_sizeSource, &QQuickItem::heightChanged, this, &VisualSource::refresh);
        QObject::connect(m_sizeSource, &QQuickItem::windowChanged, this, &VisualSource::watchWindow);
    }
    watchWindow(m_sizeSource ? m_sizeSource->window() : nullptr);
}

bool VisualSource::eventFilter(QObject* watched, QEvent* event) {
    if (event->type() == QEvent::DevicePixelRatioChange)
        refresh();
    return QObject::eventFilter(watched, event);
}

void VisualSource::setType(Type type) {
    if (m_type == type)
        return;

    m_type = type;
    emit typeChanged();
    updateNeedsVideoOutput();
}

void VisualSource::setVideoReady(bool videoReady) {
    if (m_videoReady == videoReady)
        return;

    m_videoReady = videoReady;
    emit videoReadyChanged();
}

void VisualSource::setSourceSize(const QSize& sourceSize) {
    if (m_sourceSize == sourceSize)
        return;

    m_sourceSize = sourceSize;
    emit sourceSizeChanged();
}

// Covers the item unless a crop can map the texture 1:1 onto device pixels
void VisualSource::updateImageRect() {
    QRectF rect;
    if (m_sizeSource) {
        const auto size = m_sizeSource->size();
        const auto* window = m_sizeSource->window();
        rect.setSize(size);

        if (window && !m_textureSize.isEmpty() && m_fillMode == FillMode::PreserveAspectCrop) {
            const auto dpr = window->devicePixelRatio();
            // Truncate the overflow like the cached crop does
            const QPoint origin(
                qRound((size.width() * dpr - m_bucket.width()) / 2) - (m_textureSize.width() - m_bucket.width()) / 2,
                qRound((size.height() * dpr - m_bucket.height()) / 2) -
                    (m_textureSize.height() - m_bucket.height()) / 2);
            rect = QRectF(QPointF(origin) / dpr, QSizeF(m_textureSize) / dpr);
        }
    }

    if (m_imageRect == rect)
        return;

    m_imageRect = rect;
    emit imageRectChanged();
}

void VisualSource::setImagePath(const QUrl& imagePath) {
    if (m_imagePath == imagePath)
        return;

    m_imagePath = imagePath;
    emit imagePathChanged();
}

void VisualSource::watchWindow(QQuickWindow* window) {
    QObject::disconnect(m_windowConn);
    if (m_window)
        m_window->removeEventFilter(this);

    m_window = window;
    if (window) {
        m_windowConn = QObject::connect(window, &QWindow::screenChanged, this, &VisualSource::refresh);
        window->installEventFilter(this);
    }
    refresh();
}

void VisualSource::refresh() {
    const auto updateRect = qScopeGuard([this] {
        updateImageRect();
    });

    const auto path = localPath();
    if (path.isEmpty()) {
        setImagePath({});
        return;
    }

    if (!m_sizeSource) {
        setSourceSize({});
        setImagePath(m_type == Type::Live ? QUrl() : rawUrl());
        return;
    }

    const auto* window = m_sizeSource->window();
    if (!window || m_sizeSource->size().isEmpty())
        return;

    if (m_scalable || m_type == Type::Unknown) {
        setSourceSize(m_scalable ? m_sizeSource->size().toSize() : QSize());
        setImagePath(rawUrl());
        return;
    }

    const auto bucket = ImageCache::bucketFor((m_sizeSource->size() * window->devicePixelRatio()).toSize());
    const auto key = ImageCache::keyFor(path, bucket, aspectMode());
    if (key != m_key) {
        m_key = key;
        m_bucket = bucket;
        loadBucket(bucket);
    }
}

void VisualSource::loadBucket(const QSize& bucket) {
    auto* const cache = ImageCache::instance();
    const auto path = localPath();
    const auto cached = cache->lookup(m_key);

    m_textureSize = bucket;

    if (m_type == Type::Live) {
        setSourceSize(bucket);
        m_preview = cached;
        setImagePath(m_videoReady ? QUrl() : cached);
        syncPlayer();
        return;
    }

    if (cached.isEmpty()) {
        cache->store(m_key, path, bucket, aspectMode());
        // Qt decodes the whole image, and scales before it transforms
        const auto cover = ktx::coverFor(path, bucket);
        if (m_fillMode == FillMode::PreserveAspectCrop && cover.size.isValid())
            m_textureSize = cover.size;
        setSourceSize(cover.transposed ? bucket.transposed() : bucket);
        setImagePath(QUrl::fromLocalFile(path));
    } else {
        setSourceSize(bucket);
        setImagePath(cached);
    }
}

void VisualSource::onVideoFrame(const QVideoFrame& frame) {
    if (m_videoReady && m_playing)
        return;

    m_previewTimeout.stop();
    setVideoReady(true);
    setImagePath({});

    if (!m_key.isEmpty() && ImageCache::instance()->lookup(m_key).isEmpty())
        ImageCache::instance()->store(m_key, frame.toImage(), m_bucket, aspectMode());

    if (!m_playing) {
        unload();
        releasePreviewSlot();
    }
    updateNeedsVideoOutput();
}

void VisualSource::onMediaStatusChanged(QMediaPlayer::MediaStatus status) {
    if (m_loading && (status == QMediaPlayer::InvalidMedia || status == QMediaPlayer::NoMedia)) {
        m_loading = false;
        unload();
        releasePreviewSlot();
        updateNeedsVideoOutput();
        return;
    }

    // Stopping also reports LoadedMedia, so only react to loads started here
    if (status != QMediaPlayer::LoadedMedia || !m_loading || !m_player)
        return;

    m_loading = false;
    if (m_position > 0)
        m_player->setPosition(m_position);

    if (m_playing)
        m_player->play();
    else
        m_player->pause();
}

void VisualSource::syncPlayer() {
    const auto url = m_type == Type::Live ? QUrl::fromLocalFile(localPath()) : QUrl();
    if (m_player && !m_player->source().isEmpty() && m_player->source() != url)
        unload();

    if (url.isEmpty()) {
        dequeuePreview(this);
        releasePreviewSlot();
        updateNeedsVideoOutput();
        return;
    }

    if (m_playing) {
        dequeuePreview(this);
        releasePreviewSlot();
        updateNeedsVideoOutput();

        if (!m_videoOutput)
            return;

        ensurePlayer();
        if (m_player->source() == url) {
            if (!m_loading)
                m_player->play();
            return;
        }

        m_loading = true;
        m_player->setSource(url);
        return;
    }

    if (m_player && m_player->source() == url) {
        if (m_loading)
            return;

        if (m_videoReady) {
            m_position = m_player->position();
            unload();
        }
        if (m_position == 0 && !m_preview.isEmpty()) {
            setImagePath(m_preview);
            setVideoReady(false);
        }
        updateNeedsVideoOutput();
        return;
    }

    if (!m_preview.isEmpty()) {
        dequeuePreview(this);
        releasePreviewSlot();
        if (m_position == 0) {
            setImagePath(m_preview);
            setVideoReady(false);
        }
        updateNeedsVideoOutput();
        return;
    }

    const auto previewPending = m_sizeSource && m_key.isEmpty();
    if (previewPending) {
        updateNeedsVideoOutput();
        return;
    }

    if (!m_holdingPreviewSlot) {
        enqueuePreview(this);
        updateNeedsVideoOutput();
        return;
    }

    updateNeedsVideoOutput();
    if (!m_videoOutput)
        return;

    ensurePlayer();
    m_loading = true;
    m_previewTimeout.start();
    m_player->setSource(url);
}

void VisualSource::unload() {
    m_previewTimeout.stop();
    m_loading = false;
    if (!m_player || m_player->source().isEmpty())
        return;

    ++m_generation;
    m_player->stop();
    m_player->setSource({});
    updateNeedsVideoOutput();
}

QString VisualSource::localPath() const {
    const QUrl url(m_source);
    return url.isLocalFile() ? url.toLocalFile() : m_source;
}

QUrl VisualSource::rawUrl() const {
    const QUrl url(m_source);
    return url.isLocalFile() || !url.scheme().isEmpty() ? url : QUrl::fromLocalFile(m_source);
}

Qt::AspectRatioMode VisualSource::aspectMode() const {
    switch (m_fillMode) {
    case FillMode::Stretch:
        return Qt::IgnoreAspectRatio;
    case FillMode::PreserveAspectFit:
        return Qt::KeepAspectRatio;
    case FillMode::PreserveAspectCrop:
        return Qt::KeepAspectRatioByExpanding;
    }

    Q_UNREACHABLE_RETURN(Qt::IgnoreAspectRatio);
}

} // namespace caelestia::shell::multimedia
