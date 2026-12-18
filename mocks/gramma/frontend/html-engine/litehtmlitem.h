#pragma once

#include <QHash>
#include <QImage>
#include <QNetworkAccessManager>
#include <QQuickItem>
#include <QSet>
#include <QTimer>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <memory>

QT_BEGIN_NAMESPACE
class DocumentContainer;
class DocumentContainerContext;
QT_END_NAMESPACE

class LiteHtmlItem : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QColor smartInkGround MEMBER m_smartInkGround NOTIFY smartInkChanged)
    Q_PROPERTY(QString smartDefaultColor READ smartDefaultColor NOTIFY smartInkChanged)
    Q_PROPERTY(QColor smartDefaultInk MEMBER m_smartDefaultInk NOTIFY smartInkChanged)
    Q_PROPERTY(QColor smartInk MEMBER m_smartInk NOTIFY smartInkChanged)
    // Laid over selected text and search matches; see-through, so the text below stays readable.
    Q_PROPERTY(QColor highlight MEMBER m_highlight NOTIFY smartInkChanged)
    Q_PROPERTY(QString html MEMBER m_html WRITE setHtml NOTIFY htmlChanged)
    Q_PROPERTY(int layoutWidth MEMBER m_layoutWidth NOTIFY layoutWidthChanged)
    Q_PROPERTY(QRectF viewport MEMBER m_viewport WRITE setViewport NOTIFY viewportChanged)
    Q_PROPERTY(QString messageId MEMBER m_messageId NOTIFY messageIdChanged)
    Q_PROPERTY(bool daemonImages MEMBER m_daemonImages NOTIFY daemonImagesChanged)
    Q_PROPERTY(QVariantMap inlineSources MEMBER m_inlineSources NOTIFY inlineSourcesChanged)
    Q_PROPERTY(int documentHeight READ documentHeight NOTIFY layoutChanged)
    Q_PROPERTY(int documentWidth READ documentWidth NOTIFY layoutChanged)
    Q_PROPERTY(int quoteToggleY READ quoteToggleY NOTIFY layoutChanged)
    // How much a mail laid out wider than layoutWidth is shrunk to fit it: 1, or down to minimumFitScale.
    Q_PROPERTY(qreal fitScale READ fitScale NOTIFY layoutChanged)
    Q_PROPERTY(int layoutRevision READ layoutRevision NOTIFY layoutChanged)
    Q_PROPERTY(bool probingImages READ probingImages NOTIFY imagesChanged)
    Q_PROPERTY(bool loadingOriginImages READ loadingOriginImages NOTIFY imagesChanged)
    Q_PROPERTY(int originImageCount READ originImageCount NOTIFY imagesChanged)
    Q_PROPERTY(int finishedOriginImages READ finishedOriginImages NOTIFY imagesChanged)
    Q_PROPERTY(QStringList resolvedImageUrls READ resolvedImageUrls NOTIFY imagesChanged)
    Q_PROPERTY(QStringList failedImageUrls READ failedImageUrls NOTIFY imagesChanged)
    Q_PROPERTY(bool hasMissingImages READ hasMissingImages NOTIFY imagesChanged)
    Q_PROPERTY(QRect paintedArea READ paintedArea NOTIFY tilesChanged)
    Q_PROPERTY(int tileCount READ tileCount NOTIFY tilesChanged)
    Q_PROPERTY(QString searchTerm MEMBER m_searchTerm NOTIFY searchTermChanged)
    Q_PROPERTY(int searchMatchCount READ searchMatchCount NOTIFY searchMatchesChanged)
    Q_PROPERTY(QString selectedText READ selectedText NOTIFY selectionChanged)

public:
    explicit LiteHtmlItem(QQuickItem *parent = nullptr);
    ~LiteHtmlItem() override;
    void setHtml(const QString &html);
    void setViewport(const QRectF &viewport);
    int documentHeight() const { return m_documentHeight; }
    int documentWidth() const { return m_documentWidth; }
    int quoteToggleY() const { return m_quoteToggleY; }
    qreal fitScale() const { return m_fitScale; }
    int layoutRevision() const { return m_layoutRevision; }
    bool probingImages() const { return !m_cacheProbes.isEmpty(); }
    bool loadingOriginImages() const { return !m_originImages.isEmpty(); }
    int originImageCount() const { return m_originImages.size() + m_finishedOriginImages; }
    int finishedOriginImages() const { return m_finishedOriginImages; }
    QStringList resolvedImageUrls() const;
    QStringList failedImageUrls() const;
    bool hasMissingImages() const { return !m_missingImages.isEmpty(); }
    QRect paintedArea() const { return m_paintedArea; }
    int tileCount() const { return m_tiles.size(); }
    int searchMatchCount() const { return m_searchMatchCount; }
    QString selectedText() const;
    Q_INVOKABLE QString lightenDarkText(const QString &html, const QColor &ink, const QColor &ground) const;
    Q_INVOKABLE QString fallbackBackground(const QString &html, const QString &mode,
        const QColor &primary, const QColor &overlay) const;
    Q_INVOKABLE void retryImages();
    Q_INVOKABLE void copySelection();
    // The address of the picture at a point of the document, as its src names it after inline sources are applied
    // ("cid:<attachment id>" for a picture sent with the mail), or "" where there is none.
    Q_INVOKABLE QString imageAt(qreal x, qreal y) const;

signals:
    void smartInkChanged();
    void htmlChanged();
    void viewportChanged();
    void layoutWidthChanged();
    void messageIdChanged();
    void daemonImagesChanged();
    void inlineSourcesChanged();
    void layoutChanged();
    void imagesChanged();
    void tilesChanged();
    void selectionChanged();
    void searchTermChanged();
    void searchMatchesChanged();
    void linkRequested(const QUrl &url);

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;

private:
    QString smartDefaultColor() const;
    void updateSearchMatches();
    QRect viewportTiles() const;
    void invalidateLayout(bool rebuild);
    // Fitting a wide mail to the column. Two kinds of pixels meet here:
    // - document pixels: litehtml lays the mail out, draws it and reports areas (repaints, selection, search
    //   matches) in these;
    // - item pixels: what QML sees (size, viewport, quoteToggleY, imageAt) and what tiles and mouse events use.
    // item pixels = document pixels × m_fitScale. m_fitScale is 1 unless layOut() shrinks a mail built wider
    // than layoutWidth; then the conversions below are the only places that need to know.
    void layOut();
    QPoint toDocument(const QPointF &itemPoint) const;
    void invalidateTiles(const QRect &documentArea);
    QByteArray resource(const QUrl &url);
    void requestImage(const QUrl &key, const QUrl &source, bool cacheOnly);

    QColor m_smartInkGround = Qt::transparent;
    QColor m_smartDefaultInk = Qt::white;
    QColor m_smartInk = Qt::white;
    QColor m_highlight = QColor(255, 255, 255, 100);
    QString m_html;
    QString m_searchTerm;
    QVector<QRect> m_searchRects;
    int m_searchMatchCount = 0;
    bool m_searchPending = true;
    QString m_messageId;
    QVariantMap m_inlineSources;
    QRectF m_viewport;
    bool m_daemonImages = false;
    bool m_rebuildDocument = true;
    bool m_layoutPending = true;
    int m_layoutWidth = 0;
    int m_documentHeight = 0; // item pixels
    int m_documentWidth = 0; // item pixels
    int m_quoteToggleY = 0; // item pixels
    qreal m_fitScale = 1; // item pixels per document pixel; between minimumFitScale and 1
    int m_layoutRevision = 0;
    qreal m_tileDpr = 1;
    QRect m_paintedArea;
    QRect m_cachedCells;
    QHash<QPoint, QImage> m_tiles;
    QHash<QPoint, QImage> m_previousTiles;
    QHash<QUrl, QByteArray> m_images;
    QSet<QUrl> m_missingImages;
    // Pictures sent with the mail that its source could not deliver.
    QSet<QUrl> m_failedImages;
    QSet<QUrl> m_originImages;
    QSet<QUrl> m_cacheProbes;
    int m_finishedOriginImages = 0;
    QSet<QUrl> m_requestedImages;
    QNetworkAccessManager m_network;
    QTimer m_imageLayout;
    QImage m_fontMetricsDevice{1, 1, QImage::Format_ARGB32_Premultiplied};
    std::unique_ptr<DocumentContainerContext> m_context;
    std::unique_ptr<DocumentContainer> m_document;
};
