// Copyright (C) 2021 The Qt Company Ltd.
// SPDX-License-Identifier: LicenseRef-Qt-Commercial OR GPL-3.0-only WITH Qt-GPL-exception-1.0
// From qlitehtml (https://code.qt.io/playground/qlitehtml.git, dcab056), adapted for gràmma to the
// current litehtml API: clipping, box shadows, opacity, gradients and CSS pixel units.

#pragma once

#include "container_qpainter.h"

#include <litehtml.h>

#include <QBuffer>
#include <QByteArray>
#include <QElapsedTimer>
#include <QImage>
#include <QMovie>
#include <QObject>
#include <QPainter>
#include <QPaintDevice>
#include <QPixmap>
#include <QPoint>
#include <QRect>
#include <QString>
#include <QVector>

#include <litehtml/types.h>
#include <memory>
#include <unordered_map>
#include <vector>

QT_BEGIN_NAMESPACE

class Selection
{
public:
    struct Element
    {
        litehtml::element::ptr element;
        int index = -1;
        qreal x = -1;
    };

    enum class Mode { Free, Word };

    bool isValid() const;

    void update();
    QRectF boundingRect() const;

    Element startElem;
    Element endElem;
    QVector<QRectF> selection;
    QString text;

    QPoint selectionStartDocumentPos;
    Mode mode = Mode::Free;
    bool isSelecting = false;
};

// An image that has more than one frame, e.g. an animated GIF or WebP.
// The frames are decoded on demand by QMovie, which needs the encoded data to stay alive.
class AnimatedImage
{
public:
    QByteArray data; // must outlive buffer, which must outlive movie
    std::unique_ptr<QBuffer> buffer;
    std::unique_ptr<QMovie> movie;

    bool playing = false;
    bool started = false;

    // areas in document space where the image was drawn, used for repainting it
    QVector<QRect> rects;
    // runs while a frame change was advertised via the repaint callback but the image was not
    // drawn since. If that takes too long, nobody is interested in the animation (scrolled out
    // of view, widget hidden, ...) and it is paused until the image is drawn again.
    QElapsedTimer pendingRepaint;
};

// std::hash has no specialization for QUrl, so unordered containers need an explicit hasher
struct QUrlHash
{
    std::size_t operator()(const QUrl &url) const noexcept { return qHash(url); }
};

struct Index
{
    QString text;
    // only contains leaf elements
    std::unordered_map<litehtml::element::ptr, int> elementToIndex;

    using Entry = std::pair<int, litehtml::element::ptr>;
    std::vector<Entry> indexToElement;

    Entry findElement(int index) const;
};

class DocumentContainerPrivate final : public litehtml::document_container
{
public: // document_container API
    litehtml::uint_ptr create_font(const litehtml::font_description &descr,
                                   const litehtml::document *doc,
                                   litehtml::font_metrics *fm) override;
    void delete_font(litehtml::uint_ptr hFont) override;
    litehtml::pixel_t text_width(const char *text, litehtml::uint_ptr hFont) override;
    void draw_text(litehtml::uint_ptr hdc,
                   const char *text,
                   litehtml::uint_ptr hFont,
                   litehtml::web_color color,
                   const litehtml::position &pos,
                   const litehtml::clipping *clip) override;
    void draw_text_on_background(litehtml::uint_ptr hdc, const char *text, litehtml::uint_ptr font,
                                 litehtml::web_color color, const litehtml::position &pos,
                                 const litehtml::clipping *clip,
                                 const litehtml::background *surface) override;
    litehtml::pixel_t pt_to_px(float pt) const override;
    litehtml::pixel_t get_default_font_size() const override;
    const char *get_default_font_name() const override;
    void draw_list_marker(litehtml::uint_ptr hdc, const litehtml::list_marker &marker,
                          const litehtml::clipping *clip) override;
    void load_image(const char *src, const char *baseurl, bool redraw_on_ready) override;
    void get_image_size(const char *src, const char *baseurl, litehtml::size &sz) override;
    void draw_image(litehtml::uint_ptr hdc,
                    const litehtml::background_layer &layer,
                    const std::string &url,
                    const std::string &base_url,
                    const litehtml::clipping *clip) override;
    void draw_solid_fill(litehtml::uint_ptr hdc,
                         const litehtml::background_layer &layer,
                         const litehtml::web_color &color,
                         const litehtml::clipping *clip) override;
    void draw_linear_gradient(litehtml::uint_ptr hdc,
                               const litehtml::background_layer &layer,
                               const litehtml::background_layer::linear_gradient &gradient,
                               const litehtml::clipping *clip) override;
    void draw_radial_gradient(litehtml::uint_ptr hdc,
                               const litehtml::background_layer &layer,
                               const litehtml::background_layer::radial_gradient &gradient,
                               const litehtml::clipping *clip) override;
    void draw_conic_gradient(litehtml::uint_ptr hdc,
                              const litehtml::background_layer &layer,
                              const litehtml::background_layer::conic_gradient &gradient,
                              const litehtml::clipping *clip) override;
    void draw_borders(litehtml::uint_ptr hdc,
                      const litehtml::borders &borders,
                      const litehtml::position &draw_pos,
                      bool root,
                      const litehtml::clipping *clip) override;
    void draw_box_shadow(litehtml::uint_ptr hdc,
                         const litehtml::position &box,
                         const litehtml::border_radiuses &radius,
                         const litehtml::shadow_paint &shadow,
                         const litehtml::clipping *clip) override;
    void push_opacity(litehtml::uint_ptr hdc, float opacity) override;
    void pop_opacity(litehtml::uint_ptr hdc) override;
    void draw_combobox_marker(litehtml::uint_ptr hdc,
                              const litehtml::position &pos,
                              const litehtml::web_color &color,
                              const litehtml::clipping *clip) override;
    void draw_checkbox_marker(litehtml::uint_ptr hdc,
                              const litehtml::position &pos,
                              const litehtml::web_color &color,
                              const litehtml::clipping *clip) override;
    void set_caption(const char *caption) override;
    void set_base_url(const char *base_url) override;
    void link(const std::shared_ptr<litehtml::document> &doc,
              const litehtml::element::ptr &el) override;
    void on_anchor_click(const char *url, const litehtml::element::ptr &el) override;
    void on_mouse_event(const litehtml::element::ptr &el, litehtml::mouse_event event) override;
    void set_cursor(const char *cursor) override;
    void transform_text(std::string &text, litehtml::text_transform tt) override;
    void import_css(std::string &text, const std::string &url, std::string &baseurl) override;
    void get_viewport(litehtml::position &viewport) const override;
    std::shared_ptr<litehtml::element> create_element(
        const char *tag_name,
        const litehtml::string_map &attributes,
        const std::shared_ptr<litehtml::document> &doc) override;
    void get_media_features(litehtml::media_features &media) const override;
    void get_language(std::string &language, std::string &culture) const override;

    // The painter to draw with: the innermost layer while an element is drawn with opacity.
    QPainter *painterFor(litehtml::uint_ptr hdc) const
    {
        return m_opacityLayers.empty() ? reinterpret_cast<QPainter *>(hdc) : m_opacityLayers.back().painter.get();
    }

    QPixmap getPixmap(const QUrl &url);
    QPixmap getPixmap(const QString &imageUrl, const QString &baseUrl);
    QPixmap getImageFrame(const QString &imageUrl,
                          const QString &baseUrl,
                          const QRect &documentRect);
    QPixmap getImageFrame(const QUrl &url, const QRect &documentRect);
    void loadAnimation(const QUrl &url, const QByteArray &data);
    AnimatedImage *animationForUrl(const QUrl &url) const;
    AnimatedImage *animationAt(const QPoint &documentPos) const;
    QVector<QRect> toggleAnimationAt(const QPoint &documentPos);
    void animationDrawn(AnimatedImage *animation, const QRect &documentRect);
    void animationFrameChanged(const QUrl &url);
    void drawAnimationIndicator(QPainter *painter, const QRectF &rect) const;
    QString serifFont() const;
    QString sansSerifFont() const;
    QString monospaceFont() const;
    QUrl resolveUrl(const QString &url, const QString &baseUrl) const;
    void drawSelection(QPainter *painter, const QRect &clip) const;
    void buildIndex();
    void updateSelection();
    void clearSelection();

    QPaintDevice *m_paintDevice = nullptr;
    litehtml::document::ptr m_document;
    litehtml::media_type mediaType = litehtml::media_type_screen;
    Index m_index;
    QString m_baseUrl;
    QRect m_clientRect;
    // The width the document's media queries were last answered for; -1 before it has a document.
    int m_mediaWidth = -1;
    QPoint m_scrollPosition;
    QString m_caption;
    QFont m_defaultFont = QFont(sansSerifFont(), 16);
    QByteArray m_defaultFontFamilyName = m_defaultFont.family().toUtf8();
    bool m_antialias = true;
    QHash<QUrl, QPixmap> m_pixmaps;
    std::unordered_map<QUrl, std::unique_ptr<AnimatedImage>, QUrlHash> m_animations;
    // context object for the QMovie connections, so they die with this container
    QObject m_animationContext;
    Selection m_selection;
    DocumentContainer::DataCallback m_dataCallback;
    DocumentContainer::CursorCallback m_cursorCallback;
    DocumentContainer::LinkCallback m_linkCallback;
    struct OpacityLayer
    {
        QImage image;
        std::unique_ptr<QPainter> painter;
        float opacity = 1;
    };
    std::vector<OpacityLayer> m_opacityLayers;
    DocumentContainer::TextColorCallback m_textColorCallback;
    DocumentContainer::PaletteCallback m_paletteCallback;
    DocumentContainer::ClipboardCallback m_clipboardCallback;
    DocumentContainer::RepaintCallback m_repaintCallback;
    bool m_blockLinks = false;
    bool m_linkActivated = false;
};

class DocumentContainerContextPrivate
{
public:
    QString masterCss;
};

QT_END_NAMESPACE
