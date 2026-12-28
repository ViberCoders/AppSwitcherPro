// GSTLayout.h - pure geometry for the linear switcher.
// No UIKit in here on purpose, so tests/layout_test.c can run on any computer.
#ifndef GST_LAYOUT_H
#define GST_LAYOUT_H
#include <math.h>
#include <stdbool.h>

typedef struct {
    double width, height;   // switcher bounds
    double topInset;        // free space above the content
    double bottomInset;     // free space below the content
    double panelHeight;     // Control Center panel, 0 when it is off
    bool   panelOnTop;
    bool   headersBelow;    // app icon + name under the card (Gesto style)
    double tail;            // how far the newest card can be pulled left to reveal the Quick Actions
    long   count;           // number of cards
    bool   home;            // one more place on the right, for the Home Screen card
} GSTMetrics;

#define GST_CARD_GAP      15.0   // measured from the original on an iPhone SE
#define GST_HEADER_ZONE   59.0   // room between card and panel, holds icon + name
#define GST_HEADER_ABOVE  42.0
#define GST_MAX_SCALE     0.70
#define GST_MIN_SCALE     0.20

static inline double GSTClamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }

static inline double GSTScale(GSTMetrics m) {
    if (m.height <= 0) return GST_MAX_SCALE;
    double room = m.height - m.topInset - m.bottomInset - GST_HEADER_ZONE - m.panelHeight;
    return GSTClamp(room / m.height, GST_MIN_SCALE, GST_MAX_SCALE);
}
static inline double GSTCardWidth(GSTMetrics m)  { return m.width  * GSTScale(m); }
static inline double GSTCardHeight(GSTMetrics m) { return m.height * GSTScale(m); }
static inline double GSTPitch(GSTMetrics m)      { return GSTCardWidth(m) + GST_CARD_GAP; }

// Top edge of the visible card.
static inline double GSTCardTop(GSTMetrics m) {
    double top = m.topInset + (m.headersBelow ? 0 : GST_HEADER_ABOVE);
    if (m.panelOnTop) top += m.panelHeight + (m.panelHeight > 0 ? 12.0 : 0);
    double used = GSTCardHeight(m) + GST_HEADER_ZONE + m.panelHeight;
    double spare = m.height - m.topInset - m.bottomInset - used;
    return top + (spare > 0 ? spare / 2 : 0);
}
static inline double GSTCardCenterY(GSTMetrics m) { return GSTCardTop(m) + GSTCardHeight(m) / 2; }
static inline double GSTPanelTop(GSTMetrics m) {
    return m.panelOnTop ? m.topInset : m.height - m.bottomInset - m.panelHeight;
}

// Index 0 is the most recent app and sits on the right, as in iOS.
static inline double GSTOffsetForIndex(GSTMetrics m, long i) {
    if (m.count < 1) return 0;
    if (i < 0 || i >= m.count) i = 0;       // iOS can ask about "no card" while apps open and close
    return (double)(m.count - 1 - i) * GSTPitch(m);
}
// The Home Screen card sits one place to the right of the newest app. The apps themselves do not move for it.
static inline double GSTHomeOffset(GSTMetrics m) { return m.count > 0 ? (double)m.count * GSTPitch(m) : 0; }
static inline double GSTHomeCenterX(GSTMetrics m, double offset) { return m.width / 2 + GSTHomeOffset(m) - offset; }
// Where the last card on the right is centred.
static inline double GSTLastOffset(GSTMetrics m) { return m.home ? GSTHomeOffset(m) : GSTOffsetForIndex(m, 0); }
static inline double GSTMaxOffset(GSTMetrics m) { return GSTLastOffset(m) + m.tail; }
static inline double GSTContentWidth(GSTMetrics m) { return m.width + GSTMaxOffset(m); }

// Horizontal centre of a card, in screen space, for a scroll offset.
static inline double GSTCardCenterX(GSTMetrics m, long i, double offset) {
    return m.width / 2 + GSTOffsetForIndex(m, i) - offset;
}
static inline bool GSTIsVisible(GSTMetrics m, long i, double offset, double slack) {
    double half = GSTCardWidth(m) / 2 + slack, cx = GSTCardCenterX(m, i, offset);
    return cx + half > 0 && cx - half < m.width;
}
// The card closest to the middle for a scroll offset.
static inline long GSTNearestIndex(GSTMetrics m, double offset) {
    if (m.count < 1) return 0;
    double i = (double)(m.count - 1) - round(offset / GSTPitch(m));
    return (long)GSTClamp(i, 0, (double)(m.count - 1));
}
// Always come to rest with one card centred. The Quick Actions slide away again by themselves.
static inline double GSTRestingOffset(GSTMetrics m, double current, double target, double velocity) {
    if (m.count < 1) return 0;
    double pitch = GSTPitch(m), last = GSTLastOffset(m);
    if (current > last) return target > last - pitch / 2 ? last : GSTClamp(last - pitch, 0, last);
    double page = round(target / pitch), from = round(current / pitch);
    if (page == from && fabs(velocity) > 0.3) page += velocity > 0 ? 1 : -1;
    return GSTClamp(page * pitch, 0, last);
}

// Control Center pages. A page never starts in the middle of a tall tile such as brightness, so nothing is cut in half.
// tops and bottoms are the tile edges. Fills stops and returns how many there are.
static inline int GSTPageStops(const double *tops, const double *bottoms, int n, double page, double *stops, int max) {
    double end = 0; int count = 0;
    for (int i = 0; i < n; i++) if (bottoms[i] > end) end = bottoms[i];
    if (max < 1) return 0;
    stops[count++] = 0;
    while (page > 1 && count < max && stops[count - 1] + page < end - 1) {
        double from = stops[count - 1], best = 0;
        for (int i = 0; i < n; i++) {
            double t = tops[i]; bool ok = t > from + 1 && t <= from + page + 1 && t > best;
            for (int k = 0; ok && k < n; k++) if (tops[k] < t - 1 && bottoms[k] > t + 1) ok = false;
            if (ok) best = t;
        }
        stops[count++] = best > 0 ? best : from + page;
    }
    return count;
}
// The page a drag should end on: the nearest one, at most one page away, and a flick always moves on.
static inline double GSTPanelRest(const double *stops, int n, double start, double target, double velocity) {
    if (n < 1) return 0;
    int from = 0, to = 0;
    for (int i = 1; i < n; i++) {
        if (fabs(stops[i] - start) < fabs(stops[from] - start)) from = i;
        if (fabs(stops[i] - target) < fabs(stops[to] - target)) to = i;
    }
    if (to == from && fabs(velocity) > 0.2) to += velocity > 0 ? 1 : -1;
    if (to > from + 1) to = from + 1;
    if (to < from - 1) to = from - 1;
    return stops[to < 0 ? 0 : (to >= n ? n - 1 : to)];
}

// Past the first or last page the panel follows the finger less and less, as in any iOS list.
static inline double GSTRubber(double offset, double lo, double hi, double height) {
    double over = offset < lo ? lo - offset : (offset > hi ? offset - hi : 0);
    if (over <= 0 || height <= 0) return offset;
    double give = (1 - 1 / (over * 0.55 / height + 1)) * height;
    return offset < lo ? lo - give : hi + give;
}

// Quick Actions. pull is how far the last card on the right has been dragged left of its resting place.
#define GST_QA_ROOM    170.0
#define GST_QA_SELECT   52.0   // from here an action can be chosen
#define GST_QA_NEXT    100.0   // pull further and Play becomes Next
static inline double GSTPull(GSTMetrics m, double offset) { return m.count > 0 ? offset - GSTLastOffset(m) : 0; }
static inline double GSTReveal(double pull) { return GSTClamp(pull / 60.0, 0, 1); }
static inline double GSTActionX(double width, double reveal) { return width + 40 + reveal * (-57 - 40); }
static inline double GSTActionStep(GSTMetrics m, int n) { double s = n > 0 ? GSTCardHeight(m) / n : 0; return s > 104 ? 104 : s; }
static inline double GSTActionY(GSTMetrics m, int i, int n) { return GSTCardCenterY(m) + (i - (n - 1) / 2.0) * GSTActionStep(m, n); }
// Which action is level with the finger, or -1.
static inline int GSTActionAt(GSTMetrics m, int n, double pull, double y) {
    if (n < 1 || pull < GST_QA_SELECT) return -1;
    int best = 0;
    for (int i = 1; i < n; i++) if (fabs(GSTActionY(m, i, n) - y) < fabs(GSTActionY(m, best, n) - y)) best = i;
    return fabs(GSTActionY(m, best, n) - y) <= GSTActionStep(m, n) * 0.75 ? best : -1;
}
#endif
