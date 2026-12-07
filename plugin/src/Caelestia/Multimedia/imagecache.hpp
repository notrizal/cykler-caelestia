#pragma once

#include <qimage.h>
#include <qnamespace.h>
#include <qobject.h>
#include <qsize.h>
#include <qstring.h>
#include <qthread.h>
#include <qurl.h>

namespace caelestia::shell::multimedia {

class ImageCacheWorker;

class ImageCache : public QObject {
    Q_OBJECT

public:
    Q_DISABLE_COPY_MOVE(ImageCache)

    static ImageCache* instance();

    [[nodiscard]] static QSize bucketFor(const QSize& devicePixels);
    [[nodiscard]] static QString keyFor(const QString& path, const QSize& bucket, Qt::AspectRatioMode mode);

    [[nodiscard]] QUrl lookup(const QString& key) const;
    void store(const QString& key, const QString& path, const QSize& bucket, Qt::AspectRatioMode mode);
    void store(const QString& key, const QImage& image, const QSize& bucket, Qt::AspectRatioMode mode);

signals:
    void stored(const QString& key, const QUrl& path);

private:
    explicit ImageCache();
    ~ImageCache();

    QString m_dir;
    QThread m_thread;
    ImageCacheWorker* m_worker;
};

} // namespace caelestia::shell::multimedia
