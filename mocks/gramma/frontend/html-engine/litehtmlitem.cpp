#include "litehtmlitem.h"
#include "container_qpainter.h"
#include <litehtml/master_css.h>

#include <QBuffer>
#include <QClipboard>
#include <QDir>
#include <QFontInfo>
#include <QGuiApplication>
#include <QFontDatabase>
#include <QFontInfo>
#include <QImageReader>
#include <QMouseEvent>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QPainter>
#include <QPalette>

#include <QQuickWindow>
#include <QRegularExpression>
#include <QSGImageNode>
#include <QStandardPaths>
#include <QTextBlock>
#include <QTextDocument>
#include <QTextFrame>
#include <QtMath>
#include <cmath>

namespace {
class BackgroundSample final : public QTextDocument
{
    QVariant loadResource(int, const QUrl &) override { return {}; }
};

// Reserve one alpha step to distinguish inherited reader ink from authored opaque text.
constexpr int smartDefaultAlpha = 254;
constexpr qreal minimumTextContrast = 4.5;
// A mail built wider than the reading column is shrunk to fit it, but no further than this: smaller text is
// hard to read, so such a mail keeps its size and scrolls sideways instead.
constexpr qreal minimumFitScale = 0.75;

constexpr int tileSide = 512;
constexpr int previousTileLimit = 4;
constexpr int imageByteLimit = 20 * 1024 * 1024;

struct TileNode
{
    QSGImageNode *node;
    qint64 imageKey;
};
class TilesNode : public QSGNode
{
public:
    QHash<QPoint, TileNode> tiles;
};

qreal luminance(const QColor &color)
{
    const auto linear = [](qreal channel) {
        return channel <= 0.04045 ? channel / 12.92 : std::pow((channel + 0.055) / 1.055, 2.4);
    };
    return 0.2126 * linear(color.redF()) + 0.7152 * linear(color.greenF()) + 0.0722 * linear(color.blueF());
}

qreal contrastRatio(qreal first, qreal second)
{
    return (qMax(first, second) + 0.05) / (qMin(first, second) + 0.05);
}

QColor lighterText(const QColor &original, const QColor &ink, qreal base)
{
    const qreal light = luminance(original);
    if (contrastRatio(light, base) >= minimumTextContrast || light >= luminance(ink))
        return original;

    QColor adjusted = ink;
    for (int step = 1; step < 16; ++step) {
        const qreal amount = step / 16.0;
        const auto mix = [amount](qreal from, qreal to) { return from + (to - from) * amount; };
        const QColor candidate = QColor::fromRgbF(mix(original.redF(), ink.redF()),
            mix(original.greenF(), ink.greenF()), mix(original.blueF(), ink.blueF()));
        if (contrastRatio(luminance(candidate), base) >= minimumTextContrast) {
            adjusted = candidate;
            break;
        }
    }
    return adjusted;
}

QColor smartTextColor(const QColor &original, const QColor &htmlBackground, const QColor &ground,
                      const QColor &ink, const QColor &defaultInk)
{
    const bool inheritsDefault = original.alpha() == smartDefaultAlpha
        && original.red() == defaultInk.red() && original.green() == defaultInk.green()
        && original.blue() == defaultInk.blue();
    if (ground.alpha() == 0 || (!inheritsDefault && original.alpha() != 255))
        return original;

    if (htmlBackground.isValid() && !inheritsDefault)
        return original;

    // Keep the reader default legible on authored solid backgrounds too.
    const QColor background = htmlBackground.isValid() && htmlBackground.alpha() == 255
        ? htmlBackground : ground;
    const qreal base = luminance(background);
    const QColor text = inheritsDefault ? defaultInk : original;
    if (contrastRatio(luminance(text), base) >= minimumTextContrast)
        return text;
    if (contrastRatio(1, base) < minimumTextContrast)
        return inheritsDefault ? QColor(Qt::black) : text;
    const QColor target = contrastRatio(luminance(ink), base) >= minimumTextContrast
        && luminance(ink) > base ? ink : Qt::white;
    return lighterText(text, target, base);
}

bool decodableImage(const QByteArray &bytes)
{
    if (bytes.isEmpty() || bytes.size() > imageByteLimit)
        return false;
    QBuffer buffer;
    buffer.setData(bytes);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    // Apple Mail sends the preview of a large picture as TIFF.
    static const QSet<QByteArray> rasterFormats = {"png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "avif", "tiff"};
    if (!rasterFormats.contains(reader.format()))
        return false;
    const QSize size = reader.size();
    return size.isValid() && qint64(size.width()) * size.height() <= 32 * 1024 * 1024;
}
}

QString LiteHtmlItem::smartDefaultColor() const
{
    return QStringLiteral("rgba(%1,%2,%3,%4)")
        .arg(m_smartDefaultInk.red()).arg(m_smartDefaultInk.green()).arg(m_smartDefaultInk.blue())
        .arg(QString::number(smartDefaultAlpha / 255.0, 'f', 8));
}

LiteHtmlItem::LiteHtmlItem(QQuickItem *parent)
    : QQuickItem(parent), m_context(std::make_unique<DocumentContainerContext>())
{
    // QTextDocument also reads HTML here and treats CSS generic families as font names.
    static const bool fontAliasesRegistered = [] {
        const auto font = QFontDatabase::systemFont(QFontDatabase::GeneralFont);
        QFont::insertSubstitution(QStringLiteral("sans-serif"), QFontInfo(font).family());
        return true;
    }();
    Q_UNUSED(fontAliasesRegistered);
    static const bool fontAliasInstalled = [] {
        const QString family = QFontInfo(QGuiApplication::font()).family();
        QFont::insertSubstitution(QStringLiteral("sans-serif"), family);
        return true;
    }();
    Q_UNUSED(fontAliasInstalled);
    m_context->setMasterStyleSheet(QString::fromUtf8(litehtml::master_css));
    setFlag(ItemHasContents);
    connect(this, &LiteHtmlItem::smartInkChanged, this, [this] {
        m_tiles.clear();
        m_previousTiles.clear();
        polish();
    });
    setAcceptedMouseButtons(Qt::LeftButton);
    m_network.setProxy(QNetworkProxy::NoProxy);
    m_imageLayout.setSingleShot(true);
    m_imageLayout.setInterval(50);
    connect(&m_imageLayout, &QTimer::timeout, this, [this] { invalidateLayout(true); });
    connect(this, &LiteHtmlItem::layoutWidthChanged, this, [this] { invalidateLayout(false); });
    connect(this, &LiteHtmlItem::inlineSourcesChanged, this, &LiteHtmlItem::retryImages);
    connect(this, &LiteHtmlItem::daemonImagesChanged, this, [this] {
        m_missingImages.clear();
        emit imagesChanged();
        retryImages();
    });
    connect(this, &LiteHtmlItem::messageIdChanged, this, [this] {
        m_images.clear();
        m_missingImages.clear();
        m_failedImages.clear();
        m_originImages.clear();
        m_cacheProbes.clear();
        m_finishedOriginImages = 0;
        emit imagesChanged();
        m_requestedImages.clear();
        invalidateLayout(true);
    });
    connect(this, &LiteHtmlItem::searchTermChanged, this, [this] {
        m_searchPending = true;
        polish();
    });
    connect(this, &QQuickItem::visibleChanged, this, [this] { polish(); });
    connect(this, &QQuickItem::windowChanged, this, [this] { polish(); });
}

LiteHtmlItem::~LiteHtmlItem() = default;

void LiteHtmlItem::setHtml(const QString &html)
{
    if (html == m_html)
        return;
    m_html = html;
    invalidateLayout(true);
    emit htmlChanged();
}

void LiteHtmlItem::setViewport(const QRectF &viewport)
{
    if (viewport == m_viewport)
        return;
    if (std::ceil(viewport.height()) != std::ceil(m_viewport.height()))
        invalidateLayout(false);
    m_viewport = viewport;
    if (viewportTiles() != m_cachedCells)
        polish();
    emit viewportChanged();
}

QRect LiteHtmlItem::viewportTiles() const
{
    const QRect bounds(0, 0, qMax(m_documentWidth, m_layoutWidth), m_documentHeight);
    const QRect visible = m_viewport.toAlignedRect().intersected(bounds);
    if (visible.isEmpty())
        return {};
    const QRect wanted = visible.adjusted(-tileSide, -tileSide, tileSide, tileSide).intersected(bounds);
    return QRect(QPoint(wanted.left() / tileSide, wanted.top() / tileSide),
                 QPoint(wanted.right() / tileSide, wanted.bottom() / tileSide));
}

void LiteHtmlItem::invalidateLayout(bool rebuild)
{
    m_rebuildDocument |= rebuild;
    m_layoutPending = true;
    polish();
}

void LiteHtmlItem::invalidateTiles(const QRect &documentArea)
{
    // The document reports areas in its own pixels; tiles are in the item's, which are smaller when it is fitted.
    const QRect area = QRectF(QPointF(documentArea.topLeft()) * m_fitScale, QSizeF(documentArea.size()) * m_fitScale)
                           .toAlignedRect();
    const auto invalidated = [&area](auto it) {
        return QRect(it.key() * tileSide, QSize(tileSide, tileSide)).intersects(area);
    };
    m_tiles.removeIf(invalidated);
    m_previousTiles.removeIf(invalidated);
    polish();
}

void LiteHtmlItem::updatePolish()
{
    if (!window() || !isVisible() || m_layoutWidth < 1) {
        m_previousTiles.clear();
        if (!m_tiles.isEmpty()) {
            m_tiles.clear();
            m_paintedArea = {};
            m_cachedCells = {};
            emit tilesChanged();
            update();
        }
        return;
    }
    if (m_rebuildDocument) {
        m_document = std::make_unique<DocumentContainer>();
        m_document->setMediaType(DocumentContainer::MediaType::Screen);
        m_document->setPaintDevice(&m_fontMetricsDevice);
        m_document->setTextColorCallback([this](const QColor &ink, const QColor &background) {
            return smartTextColor(ink, background, m_smartInkGround, m_smartInk, m_smartDefaultInk);
        });
        m_document->setPaletteCallback([this] {
            QPalette palette = QGuiApplication::palette();
            palette.setColor(QPalette::Highlight, m_highlight);
            return palette;
        });
        m_document->setClipboardCallback([this](bool copy) {
            if (copy && QGuiApplication::clipboard()->supportsSelection())
                QGuiApplication::clipboard()->setText(selectedText(), QClipboard::Selection);
        });
        m_document->setDataCallback([this](const QUrl &url) { return resource(url); });
        m_document->setCursorCallback([this](const QCursor &cursor) { setCursor(cursor); });
        m_document->setLinkCallback([this](const QUrl &url) {
            if (url.scheme() == "http" || url.scheme() == "https")
                emit linkRequested(url);
        });
        m_document->setRepaintCallback([this](const QRect &rect) { invalidateTiles(rect); });
        m_document->setDocument(m_html.toUtf8(), m_context.get());
        m_rebuildDocument = false;
    }
    if (m_layoutPending) {
        layOut();
        m_layoutPending = false;
        ++m_layoutRevision;
        m_searchPending = true;
        m_tiles.clear();
        m_previousTiles.clear();
        emit layoutChanged();
    }

    if (m_searchPending)
        updateSearchMatches();

    const qreal dpr = window()->effectiveDevicePixelRatio();
    if (!qFuzzyCompare(m_tileDpr, dpr)) {
        m_tileDpr = dpr;
        m_tiles.clear();
        m_previousTiles.clear();
    }
    const QRect bounds(0, 0, qMax(m_documentWidth, m_layoutWidth), m_documentHeight);
    // Cache one tile around the visible rectangle. A scroll within those
    // same cells only moves existing scene graph textures.
    const QRect cells = viewportTiles();
    if (cells == m_cachedCells && m_tiles.size() == cells.width() * cells.height())
        return;
    QRect painted;
    QHash<QPoint, QImage> next;
    if (!cells.isEmpty()) {
        for (int row = cells.top(); row <= cells.bottom(); ++row) {
            for (int column = cells.left(); column <= cells.right(); ++column) {
                const QPoint cell(column, row);
                const QRect tile = QRect(cell * tileSide, QSize(tileSide, tileSide)).intersected(bounds);
                QImage image = m_tiles.value(cell);
                if (image.isNull())
                    image = m_previousTiles.value(cell);
                if (image.isNull()) {
                    image = QImage(QSize(qCeil(tile.width() * dpr), qCeil(tile.height() * dpr)),
                                   QImage::Format_ARGB32_Premultiplied);
                    image.setDevicePixelRatio(dpr);
                    image.fill(Qt::transparent);
                    QPainter painter(&image);
                    painter.setRenderHint(QPainter::SmoothPixmapTransform);
                    painter.translate(-tile.topLeft());
                    painter.setClipRect(tile);
                    // The document draws in its own pixels; a fitted mail is shrunk while it is drawn, so text
                    // and lines stay sharp.
                    painter.scale(m_fitScale, m_fitScale);
                    const QRect area = QRectF(QPointF(tile.topLeft()) / m_fitScale, QSizeF(tile.size()) / m_fitScale)
                                           .toAlignedRect();
                    m_document->draw(&painter, area);
                    for (const QRect &match : std::as_const(m_searchRects)) {
                        if (area.intersects(match))
                            painter.fillRect(match, m_highlight);
                    }
                }
                painted = painted.united(tile);
                next.insert(cell, image);
            }
        }
    }
    const bool changed = m_paintedArea != painted || m_tiles != next;
    if (cells != m_cachedCells) {
        // Reversing direction can reuse the last strip without keeping its GPU textures.
        const QRect neighbors = cells.adjusted(-1, -1, 1, 1);
        m_previousTiles.removeIf([&](auto it) {
            return cells.isEmpty() || cells.contains(it.key()) || !neighbors.contains(it.key());
        });
        if (!cells.isEmpty()) {
            for (auto it = m_tiles.cbegin(); it != m_tiles.cend(); ++it) {
                if (cells.contains(it.key()) || !neighbors.contains(it.key()))
                    continue;
                if (m_previousTiles.size() >= previousTileLimit)
                    m_previousTiles.erase(m_previousTiles.begin());
                m_previousTiles.insert(it.key(), it.value());
            }
        }
    }
    m_tiles.swap(next);
    m_cachedCells = cells;
    m_paintedArea = painted;
    if (changed) {
        emit tilesChanged();
        update();
    }
}

void LiteHtmlItem::layOut()
{
    const int height = qMax(1, qCeil(m_viewport.height()));
    m_document->render(m_layoutWidth, height);
    m_fitScale = 1;
    // A mail built for a fixed width wider than the column is laid out at that width and shrunk to the column,
    // so its design stays whole instead of being cut off at the column's edge.
    const int natural = m_document->documentWidth();
    if (natural > m_layoutWidth && qreal(m_layoutWidth) / natural >= minimumFitScale) {
        m_document->render(natural, qCeil(height * qreal(natural) / m_layoutWidth));
        // Laid out wider, content set in percentages can grow along; it is fitted as long as it still may be.
        const int wide = qMax(natural, m_document->documentWidth());
        if (qreal(m_layoutWidth) / wide >= minimumFitScale)
            m_fitScale = qreal(m_layoutWidth) / wide;
        else
            m_document->render(m_layoutWidth, height);
    }
    // Shrunk to item pixels; the small allowance keeps rounding from adding a pixel that would scroll sideways.
    m_documentWidth = qCeil(m_document->documentWidth() * m_fitScale - 0.01);
    m_documentHeight = qCeil(m_document->documentHeight() * m_fitScale);
    m_quoteToggleY = qMax(0, qRound(m_document->anchorY("gramma-quote-toggle-slot") * m_fitScale));
}

QPoint LiteHtmlItem::toDocument(const QPointF &itemPoint) const
{
    return (itemPoint / m_fitScale).toPoint();
}

void LiteHtmlItem::updateSearchMatches()
{
    m_searchPending = false;
    m_searchRects.clear();
    int matches = 0;
    const QString term = m_searchTerm.trimmed();
    if (!term.isEmpty()) {
        // The container exposes find results as document-space selection rectangles.
        // Clear the transient selection outside the document after collecting them.
        const QPoint outside(-1, -1);
        m_document->mousePressEvent(outside, outside, Qt::LeftButton);
        while (true) {
            bool wrapped = false;
            bool found = false;
            QVector<QRect> rectangles;
            m_document->findText(term, {}, false, &wrapped, &found, nullptr, &rectangles);
            if (wrapped || !found || rectangles.isEmpty() || m_searchRects.endsWith(rectangles.constLast()))
                break;
            m_searchRects.append(rectangles);
            ++matches;
        }
        m_document->mousePressEvent(outside, outside, Qt::LeftButton);
        m_document->mouseReleaseEvent(outside, outside, Qt::LeftButton);
        emit selectionChanged();
    }
    m_tiles.clear();
    m_previousTiles.clear();
    if (matches != m_searchMatchCount) {
        m_searchMatchCount = matches;
        emit searchMatchesChanged();
    }
}

QSGNode *LiteHtmlItem::updatePaintNode(QSGNode *node, UpdatePaintNodeData *)
{
    auto *root = node ? static_cast<TilesNode *>(node) : new TilesNode;
    for (auto it = root->tiles.begin(); it != root->tiles.end();) {
        const auto image = m_tiles.constFind(it.key());
        if (image != m_tiles.constEnd() && image.value().cacheKey() == it->imageKey) {
            ++it;
        } else {
            root->removeChildNode(it->node);
            delete it->node;
            it = root->tiles.erase(it);
        }
    }
    for (auto it = m_tiles.constBegin(); it != m_tiles.constEnd(); ++it) {
        if (root->tiles.contains(it.key()))
            continue;
        auto *texture = window()->createTextureFromImage(it.value());
        if (!texture)
            continue;
        auto *tile = window()->createImageNode();
        tile->setTexture(texture);
        tile->setOwnsTexture(true);
        tile->setRect(QRectF(it.key() * tileSide, it.value().deviceIndependentSize()));
        root->appendChildNode(tile);
        root->tiles.insert(it.key(), {tile, it.value().cacheKey()});
    }
    return root;
}

QStringList LiteHtmlItem::failedImageUrls() const
{
    QStringList urls;
    for (const auto &url : m_failedImages)
        urls.append(url.toString(QUrl::FullyEncoded));
    return urls;
}

QStringList LiteHtmlItem::resolvedImageUrls() const
{
    QStringList urls;
    for (auto it = m_images.cbegin(); it != m_images.cend(); ++it)
        urls.append(it.key().toString(QUrl::FullyEncoded));
    return urls;
}

QByteArray LiteHtmlItem::resource(const QUrl &url)
{
    if (m_images.contains(url))
        return m_images.value(url);
    if (url.scheme() == "data") {
        const QByteArray encoded = url.toEncoded();
        const auto comma = encoded.indexOf(',');
        if (comma < 0 || encoded.size() > 2 * imageByteLimit || !encoded.startsWith("data:image/"))
            return {};
        const auto payload = QByteArray::fromPercentEncoding(encoded.mid(comma + 1));
        const auto bytes = encoded.left(comma).endsWith(";base64") ? QByteArray::fromBase64(payload) : payload;
        if (!decodableImage(bytes))
            return {};
        m_images.insert(url, bytes);
        QMetaObject::invokeMethod(this, &LiteHtmlItem::imagesChanged, Qt::QueuedConnection);
        return bytes;
    }

    const bool external = url.scheme() == "https";
    QUrl source(m_inlineSources.value(external ? url.toString(QUrl::FullyEncoded) : url.path()).toString());
    if ((external || url.scheme() == "cid") && source.scheme() == "data") {
        const auto bytes = resource(source);
        if (!bytes.isEmpty())
            m_images.insert(url, bytes);
        return bytes;
    }
    if (external && !url.host().isEmpty() && url.userInfo().isEmpty()) {
        if (!m_daemonImages && !m_missingImages.contains(url)) {
            m_missingImages.insert(url);
            QMetaObject::invokeMethod(this, &LiteHtmlItem::imagesChanged, Qt::QueuedConnection);
        }
        if (m_daemonImages && source.isEmpty() && !m_messageId.isEmpty()) {
            source = QUrl::fromEncoded("gramma-image://mail/v1/messages/"
                + QUrl::toPercentEncoding(m_messageId) + "/remote-image?url="
                + QUrl::toPercentEncoding(url.toString(QUrl::FullyEncoded)));
        }
    } else if (url.scheme() != "cid") {
        return {};
    }
    if (source.scheme() == "gramma-image" && source.host() == "mail"
            && source.path().startsWith("/v1/messages/" + m_messageId + "/")
            && !m_requestedImages.contains(url)) {
        m_requestedImages.insert(url);
        requestImage(url, source, external);
    }
    return {};
}

void LiteHtmlItem::requestImage(const QUrl &key, const QUrl &source, bool cacheOnly)
{
    QUrl endpoint = source;
    endpoint.setScheme("unix+http");
    endpoint.setHost("localhost");
    QNetworkRequest request(endpoint);
    request.setAttribute(QNetworkRequest::FullLocalServerNameAttribute, qEnvironmentVariable("GRAMMA_SOCKET",
        QDir(qEnvironmentVariable("XDG_RUNTIME_DIR", QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)))
            .filePath("gramma-mock/mail.sock")));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    if (cacheOnly) {
        request.setRawHeader("Cache-Control", "only-if-cached");
        m_cacheProbes.insert(key);
        QMetaObject::invokeMethod(this, &LiteHtmlItem::imagesChanged, Qt::QueuedConnection);
    }
    request.setTransferTimeout(cacheOnly ? 5000 : 40000);
    if (!cacheOnly && key.scheme() == "https") {
        if (m_originImages.isEmpty())
            m_finishedOriginImages = 0;
        m_originImages.insert(key);
        m_missingImages.remove(key);
        emit imagesChanged();
    }
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > imageByteLimit)
            reply->abort();
    });
    const QString messageId = m_messageId;
    connect(reply, &QNetworkReply::finished, this, [this, key, source, cacheOnly, reply, messageId] {
        reply->deleteLater();
        if (messageId != m_messageId)
            return;
        if (cacheOnly)
            m_cacheProbes.remove(key);
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (cacheOnly && status == 504 && reply->rawHeader("X-Mail-Image-Origin-Allowed") == "true") {
            requestImage(key, source, false);
            return;
        }
        if (!cacheOnly && m_originImages.remove(key))
            ++m_finishedOriginImages;
        const bool imageReply = status == 200 && reply->error() == QNetworkReply::NoError
            && reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().startsWith("image/");
        const auto bytes = imageReply ? reply->readAll() : QByteArray{};
        if (decodableImage(bytes)) {
            m_images.insert(key, bytes);
            m_missingImages.remove(key);
            m_imageLayout.start();
        } else if (cacheOnly && status == 504) {
            m_missingImages.insert(key);
        } else if (key.scheme() == "cid") {
            m_failedImages.insert(key);
        }
        emit imagesChanged();
    });
}

QString LiteHtmlItem::lightenDarkText(const QString &html, const QColor &ink, const QColor &ground) const
{
    constexpr auto insensitive = QRegularExpression::CaseInsensitiveOption;
    // Keep author-provided colour pairs together, including coloured panels and gradients.
    static const QRegularExpression backgrounds(
        QStringLiteral(R"((?:\bbgcolor\s*=|\bbackground(?:-color|-image)?\s*:\s*(?!(?:transparent|none)\s*[;}"'])))"),
        insensitive);
    if (backgrounds.match(html).hasMatch() || ground.lightnessF() >= 0.5)
        return html;

    static const QRegularExpression regions(
        QStringLiteral(R"rx(<style\b[^>]*>([\s\S]*?)</style\s*>|\bstyle\s*=\s*(?:"([^"]*)"|'([^']*)')|<font\b[^>]*?\scolor\s*=\s*["']?([#\w]+))rx"),
        insensitive);
    static const QRegularExpression declarations(
        QStringLiteral(R"((?:^|[;{])\s*color\s*:\s*(#[0-9a-f]{3,8}\b|rgb\([^)]*\)|[a-z]+\b))"), insensitive);
    static const QRegularExpression rgb(
        QStringLiteral(R"(^rgb\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)$)"), insensitive);
    const qreal base = luminance(ground);
    struct Edit { qsizetype start; qsizetype length; QColor colour; };
    QList<Edit> edits;
    const auto add = [&](qsizetype offset, const QString &value) {
        QString css = value;
        if (css.startsWith('#') && css.size() == 4) {
            css = QStringLiteral("#%1%1%2%2%3%3").arg(css[1], css[2], css[3]);
        } else if (css.startsWith('#') && css.size() != 7) {
            return;
        }
        const auto components = rgb.match(css);
        const QColor original = components.hasMatch()
            ? QColor(qMin(255, components.captured(1).toInt()), qMin(255, components.captured(2).toInt()),
                     qMin(255, components.captured(3).toInt()))
            : QColor::fromString(css);
        if (!original.isValid() || original.alpha() != 255)
            return;
        const QColor adjusted = lighterText(original, ink, base);
        if (adjusted == original)
            return;
        edits.append({offset, value.size(), adjusted});
    };
    auto matches = regions.globalMatch(html);
    while (matches.hasNext()) {
        const auto region = matches.next();
        if (region.capturedStart(4) >= 0) {
            add(region.capturedStart(4), region.captured(4));
            continue;
        }
        const int group = region.capturedStart(1) >= 0 ? 1 : (region.capturedStart(2) >= 0 ? 2 : 3);
        auto styles = declarations.globalMatch(region.captured(group));
        while (styles.hasNext()) {
            const auto style = styles.next();
            add(region.capturedStart(group) + style.capturedStart(1), style.captured(1));
        }
    }
    QString result = html;
    for (auto edit = edits.crbegin(); edit != edits.crend(); ++edit)
        result.replace(edit->start, edit->length, edit->colour.name());
    return result;
}

QString LiteHtmlItem::fallbackBackground(const QString &html, const QString &mode,
    const QColor &primary, const QColor &overlay) const
{
    if (mode == "none")
        return mode;
    BackgroundSample sample;
    sample.setHtml(html);
    const auto *root = sample.rootFrame();
    const auto hasBackground = [](const QTextFrame *frame) {
        return frame && frame->frameFormat().background().style() != Qt::NoBrush;
    };
    if (hasBackground(root) || hasBackground(root->childFrames().value(0)))
        return QStringLiteral("none");
    if (mode != "auto")
        return mode;

    const auto luminance = [](const QColor &color) {
        const auto linear = [](qreal value) {
            return value <= 0.04045 ? value / 12.92 : std::pow((value + 0.055) / 1.055, 2.4);
        };
        return 0.2126 * linear(color.redF()) + 0.7152 * linear(color.greenF())
            + 0.0722 * linear(color.blueF());
    };
    const auto primaryValue = luminance(primary);
    const auto overlayValue = luminance(overlay);
    const auto contrast = [](qreal a, qreal b) {
        return (qMax(a, b) + 0.05) / (qMin(a, b) + 0.05);
    };
    qreal score = 0;
    int remaining = 200;
    for (auto block = sample.begin(); block.isValid() && remaining > 0; block = block.next()) {
        for (auto it = block.begin(); !it.atEnd() && remaining > 0; ++it) {
            const auto part = it.fragment();
            const auto brush = part.charFormat().foreground();
            const auto weight = qMin<qsizetype>(1000, part.text().trimmed().size());
            if (brush.style() == Qt::NoBrush || weight == 0)
                continue;
            const auto value = luminance(brush.color());
            score += weight * (contrast(value, primaryValue) - contrast(value, overlayValue));
            --remaining;
        }
    }
    return score > 0 ? QStringLiteral("primary") : QStringLiteral("overlay");
}

void LiteHtmlItem::retryImages()
{
    m_requestedImages = m_originImages | m_cacheProbes;
    if (!m_failedImages.isEmpty()) {
        m_failedImages.clear();
        emit imagesChanged();
    }
    invalidateLayout(true);
}

QString LiteHtmlItem::selectedText() const
{
    return m_document ? m_document->selectedText() : QString{};
}

void LiteHtmlItem::copySelection()
{
    if (!selectedText().isEmpty())
        QGuiApplication::clipboard()->setText(selectedText());
}

QString LiteHtmlItem::imageAt(qreal x, qreal y) const
{
    if (!m_document)
        return {};
    const QPoint point = toDocument(QPointF(x, y));
    return m_document->imageAt(point, point).toString();
}

void LiteHtmlItem::mousePressEvent(QMouseEvent *event)
{
    if (!m_document)
        return;
    forceActiveFocus(Qt::MouseFocusReason);
    const QPoint point = toDocument(event->position());
    for (const auto &rect : m_document->mousePressEvent(point, point, event->button()))
        invalidateTiles(rect);
}
void LiteHtmlItem::mouseMoveEvent(QMouseEvent *event)
{
    if (!m_document)
        return;
    const QPoint point = toDocument(event->position());
    for (const auto &rect : m_document->mouseMoveEvent(point, point))
        invalidateTiles(rect);
    emit selectionChanged();
}
void LiteHtmlItem::mouseReleaseEvent(QMouseEvent *event)
{
    if (!m_document)
        return;
    const QPoint point = toDocument(event->position());
    for (const auto &rect : m_document->mouseReleaseEvent(point, point, event->button()))
        invalidateTiles(rect);
    emit selectionChanged();
}
void LiteHtmlItem::mouseDoubleClickEvent(QMouseEvent *event)
{
    if (!m_document)
        return;
    const QPoint point = toDocument(event->position());
    for (const auto &rect : m_document->mouseDoubleClickEvent(point, point, event->button()))
        invalidateTiles(rect);
    emit selectionChanged();
}
