import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

//! Precomputes and renders the outer segmented ring, C1-tangent contoured inner
//! progress ring, badges, dashboard typography, transition overlay, pre-start
//! screen, and transient banners for the 416x416 Epix Pro (Gen 2) 47mm AMOLED.
class RingRenderer {
    public static const APP_VERSION = "0.2.0";

    // Standardized AMOLED color palette (PRD Section 3.5)
    public static const C_BLACK = 0x000000;
    public static const C_WHITE = 0xFFFFFF;
    public static const C_HEX_GREEN = 0x005500;
    public static const C_SEG_GREEN = 0x00AA00;
    public static const C_GRAY_TRACK = 0x555555;
    public static const C_ORANGE = 0xFF5500;
    public static const C_PILL_ORANGE = 0xCC3D00;
    public static const C_PACE_AMBER = 0xFFAA00;
    public static const C_CYAN = 0x00FFFF;
    public static const C_LILAC = 0xCC99FF;
    public static const C_LABEL_GRAY = 0xAAAAAA;
    public static const C_HR_Z1 = 0xAAAAAA;
    public static const C_HR_Z2 = 0x00AAFF;
    public static const C_HR_Z3 = 0x00FF00;
    public static const C_HR_Z4 = 0xFF5500;
    public static const C_HR_Z5 = 0xFF0000;
    public static const C_DELTA_POS = 0x00FF00;
    public static const C_DELTA_NEG = 0xFF0000;

    // Inner track primitive types
    private static const PRIM_LINE = 0;
    private static const PRIM_ARC = 1;

    // Screen geometry
    public var width as Number;
    public var height as Number;
    public var cx as Number;
    public var cy as Number;
    public var screenRadius as Number;
    private var scale as Float;

    // Outer segmented ring
    private var rOuterMid as Number;
    private var outerPenW as Number;
    private var segCount as Number;
    private var segStartCompass as Array<Float>;
    private var segEndCompass as Array<Float>;

    // Badges
    private var hexPoints as Array<Graphics.Point2D>;
    private var hexCenterY as Number;
    private var pillCenterY as Number;
    private var pillWidth as Number;
    private var pillHeight as Number;
    private var pillLeft as Number;
    private var pillTop as Number;
    private var pillCornerR as Number;

    // Precomputed C1-tangent contoured inner track (9 primitives, 0.0..1.0 clockwise from 12:00)
    private var innerBasePenW as Number;
    private var innerProgPenW as Number;
    private var primType as Array<Number>;
    private var primX1 as Array<Float>;
    private var primY1 as Array<Float>;
    private var primX2 as Array<Float>;
    private var primY2 as Array<Float>;
    private var primRadius as Array<Float>;
    private var primStartCompass as Array<Float>;
    private var primEndCompass as Array<Float>;
    private var primSStart as Array<Float>;
    private var primSEnd as Array<Float>;

    // Cached layout metrics & fonts
    private var lastLapsPerMicro as Number;
    private var lastMicrosPerMacro as Number;
    private var lastPillWidth as Number;
    private var statusY as Number;
    private var statusPillH as Number;
    private var metricHeaderY as Number;
    private var metricValueY as Number;
    private var dividerTopY as Number;
    private var dividerBotY as Number;
    private var bottomRowY as Number;
    private var metricFont as Graphics.FontType;
    private var statusRegFont as Graphics.FontType;
    private var statusBoldFont as Graphics.FontType;
    private var hexRegFont as Graphics.FontType;
    private var hexBoldFont as Graphics.FontType;
    private var pillFont as Graphics.FontType;
    private var bottomFont as Graphics.FontType;
    private var transLetterFont as Graphics.FontType;
    private var transCountdownFont as Graphics.FontType;
    private var transDistFont as Graphics.FontType;

    public var isReady as Boolean;

    public function initialize() {
        width = 416;
        height = 416;
        cx = 208;
        cy = 208;
        screenRadius = 208;
        scale = 1.0f;

        rOuterMid = 188;
        outerPenW = 28;
        segCount = 10;
        segStartCompass = [] as Array<Float>;
        segEndCompass = [] as Array<Float>;

        hexPoints = [] as Array<Graphics.Point2D>;
        hexCenterY = 28;
        pillCenterY = 389;
        pillWidth = 72;
        pillHeight = 38;
        pillLeft = 172;
        pillTop = 370;
        pillCornerR = 19;

        innerBasePenW = 2;
        innerProgPenW = 6;
        primType = [] as Array<Number>;
        primX1 = [] as Array<Float>;
        primY1 = [] as Array<Float>;
        primX2 = [] as Array<Float>;
        primY2 = [] as Array<Float>;
        primRadius = [] as Array<Float>;
        primStartCompass = [] as Array<Float>;
        primEndCompass = [] as Array<Float>;
        primSStart = [] as Array<Float>;
        primSEnd = [] as Array<Float>;

        lastLapsPerMicro = -1;
        lastMicrosPerMacro = -1;
        lastPillWidth = -1;
        statusY = 124;
        statusPillH = 44;
        metricHeaderY = 176;
        metricValueY = 216;
        dividerTopY = 172;
        dividerBotY = 252;
        bottomRowY = 296;
        metricFont = Graphics.FONT_NUMBER_MEDIUM;
        statusRegFont = Graphics.FONT_LARGE;
        statusBoldFont = Graphics.FONT_LARGE;
        hexRegFont = Graphics.FONT_LARGE;
        hexBoldFont = Graphics.FONT_LARGE;
        pillFont = Graphics.FONT_LARGE;
        bottomFont = Graphics.FONT_LARGE;
        transLetterFont = Graphics.FONT_LARGE;
        transCountdownFont = Graphics.FONT_NUMBER_THAI_HOT;
        transDistFont = Graphics.FONT_NUMBER_MILD;

        isReady = false;
    }

    public function needsRecompute(lapsPerMicro as Number, microsPerMacro as Number, desiredPillW as Number) as Boolean {
        if (!isReady) {
            return true;
        }
        return (lapsPerMicro != lastLapsPerMicro ||
                microsPerMacro != lastMicrosPerMacro ||
                desiredPillW != lastPillWidth);
    }

    public function computePillWidthForText(dc as Graphics.Dc, lapText as String) as Number {
        var baseW = Math.round(76.0f * scale).toNumber();
        if (lapText.length() <= 2) {
            return baseW;
        }
        var tw = dc.getTextWidthInPixels(lapText, pillFont);
        var pad = Math.round(26.0f * scale).toNumber();
        var needed = tw + pad;
        return (needed > baseW) ? needed : baseW;
    }

    public function precomputeLayout(
        dc as Graphics.Dc,
        w as Number,
        h as Number,
        lapsPerMicro as Number,
        microsPerMacro as Number,
        desiredPillW as Number
    ) as Void {
        width = w;
        height = h;
        cx = w / 2;
        cy = h / 2;
        screenRadius = (cx < cy) ? cx : cy;
        scale = screenRadius.toFloat() / 208.0f;

        lastLapsPerMicro = lapsPerMicro;
        lastMicrosPerMacro = microsPerMacro;
        lastPillWidth = desiredPillW;

        // Outer ring dimensions (6 px bezel margin on 416x416: 188 + 14 = 202 <= 208)
        rOuterMid = Math.round(188.0f * scale).toNumber();
        outerPenW = Math.round(28.0f * scale).toNumber();
        if (outerPenW < 10) {
            outerPenW = 10;
        }

        // Top hexagon (#005500, y=6..50, ~116x44 on 416x416, safely inside rim)
        var hexTopY = Math.round(6.0f * scale).toNumber();
        var hexBotY = Math.round(50.0f * scale).toNumber();
        var hexMidY = (hexTopY + hexBotY) / 2;
        var hexTopHalfW = Math.round(40.0f * scale).toNumber();
        var hexSideHalfW = Math.round(58.0f * scale).toNumber();
        var hexBotHalfW = Math.round(42.0f * scale).toNumber();
        hexCenterY = hexMidY;
        hexPoints = [
            [cx - hexTopHalfW, hexTopY],
            [cx + hexTopHalfW, hexTopY],
            [cx + hexSideHalfW, hexMidY],
            [cx + hexBotHalfW, hexBotY],
            [cx - hexBotHalfW, hexBotY],
            [cx - hexSideHalfW, hexMidY]
        ] as Array<Graphics.Point2D>;

        // Bottom oval pill (#FF5500, y=369..409, ~76x40 for 1-2 digits)
        pillHeight = Math.round(40.0f * scale).toNumber();
        pillWidth = desiredPillW;
        pillTop = h - Math.round(7.0f * scale).toNumber() - pillHeight;
        pillLeft = cx - (pillWidth / 2);
        pillCenterY = pillTop + (pillHeight / 2);
        pillCornerR = pillHeight / 2;

        // Dynamic outer ring openings via arcsin(halfWidth / R_outer_mid) + padding
        var radToDeg = 180.0f / Math.PI.toFloat();
        var hexRatio = hexSideHalfW.toFloat() / rOuterMid.toFloat();
        if (hexRatio > 0.9f) { hexRatio = 0.9f; }
        var topOpenDeg = (Math.asin(hexRatio).toFloat() * radToDeg) + 5.0f;
        if (topOpenDeg < 23.0f) { topOpenDeg = 23.0f; }

        var pillHalfW = pillWidth.toFloat() / 2.0f;
        var pillRatio = pillHalfW / rOuterMid.toFloat();
        if (pillRatio > 0.9f) { pillRatio = 0.9f; }
        var botOpenDeg = (Math.asin(pillRatio).toFloat() * radToDeg) + 6.0f;
        if (botOpenDeg < 17.0f) { botOpenDeg = 17.0f; }

        // Precompute outer ring segments distributed cleanly across left and right sides
        segCount = lapsPerMicro * microsPerMacro;
        if (segCount < 1) {
            segCount = 1;
        }
        segStartCompass = new Array<Float>[segCount];
        segEndCompass = new Array<Float>[segCount];

        var rightCount = (segCount + 1) / 2;
        var leftCount = segCount - rightCount;
        // Special alignment for even 2-micro macro (e.g. 5+5)
        if (microsPerMacro >= 2 && (segCount % 2) == 0) {
            rightCount = segCount / 2;
            leftCount = segCount / 2;
        }

        var sideSpan = 180.0f - topOpenDeg - botOpenDeg;
        if (sideSpan < 20.0f) {
            sideSpan = 20.0f;
        }

        // Right half (clockwise top-to-bottom): [topOpenDeg .. 180 - botOpenDeg]
        var rightGap = (rightCount > 1) ? ((rightCount <= 6) ? 5.0f : (20.0f / (rightCount - 1).toFloat())) : 0.0f;
        var rightSegArc = (sideSpan - (rightGap * (rightCount - 1).toFloat())) / rightCount.toFloat();
        var cursor = topOpenDeg;
        for (var i = 0; i < rightCount; i++) {
            segStartCompass[i] = cursor;
            segEndCompass[i] = cursor + rightSegArc;
            cursor += rightSegArc + rightGap;
        }

        // Left half (clockwise bottom-to-top): [180 + botOpenDeg .. 360 - topOpenDeg]
        if (leftCount > 0) {
            var leftGap = (leftCount > 1) ? ((leftCount <= 6) ? 5.0f : (20.0f / (leftCount - 1).toFloat())) : 0.0f;
            var leftSegArc = (sideSpan - (leftGap * (leftCount - 1).toFloat())) / leftCount.toFloat();
            cursor = 180.0f + botOpenDeg;
            for (var j = 0; j < leftCount; j++) {
                segStartCompass[rightCount + j] = cursor;
                segEndCompass[rightCount + j] = cursor + leftSegArc;
                cursor += leftSegArc + leftGap;
            }
        }

        // Precompute C1-tangent contoured inner progress ring (9 analytical primitives)
        precomputeContouredInnerTrack(hexBotY, pillTop);

        // Typography positions
        statusY = Math.round(124.0f * scale).toNumber();
        statusPillH = Math.round(48.0f * scale).toNumber();
        metricHeaderY = Math.round(175.0f * scale).toNumber();
        metricValueY = Math.round(220.0f * scale).toNumber();
        dividerTopY = Math.round(164.0f * scale).toNumber();
        dividerBotY = Math.round(256.0f * scale).toNumber();
        bottomRowY = Math.round(298.0f * scale).toNumber();

        // Sunlight-readable scalable vector fonts (with safe bitmap fallbacks)
        statusRegFont = loadVectorFont(["RobotoCondensedRegular", "Swiss721Regular"], 38, Graphics.FONT_LARGE);
        statusBoldFont = loadVectorFont(["RobotoCondensedBold", "Swiss721Bold"], 38, Graphics.FONT_LARGE);
        hexRegFont = loadVectorFont(["RobotoCondensedRegular", "Swiss721Regular"], 36, Graphics.FONT_LARGE);
        hexBoldFont = loadVectorFont(["RobotoCondensedBold", "Swiss721Bold"], 36, Graphics.FONT_LARGE);
        pillFont = loadVectorFont(["RobotoCondensedBold", "Swiss721Bold"], 36, Graphics.FONT_LARGE);
        bottomFont = loadVectorFont(["RobotoCondensedBold", "Swiss721Bold"], 38, Graphics.FONT_LARGE);

        // Pick largest metric number font where "100.00" fits cleanly inside a column
        var maxColW = Math.round(144.0f * scale).toNumber();
        var chosenMetric = null as Graphics.FontType?;
        if (Graphics has :getVectorFont) {
            try {
                var vf62 = Graphics.getVectorFont({
                    :face => ["BionicBold", "RobotoCondensedBold"],
                    :size => Math.round(62.0f * scale).toNumber()
                });
                if (vf62 != null && dc.getTextWidthInPixels("100.00", vf62) <= maxColW) {
                    chosenMetric = vf62;
                } else {
                    var vf58 = Graphics.getVectorFont({
                        :face => ["BionicBold", "RobotoCondensedBold"],
                        :size => Math.round(58.0f * scale).toNumber()
                    });
                    if (vf58 != null && dc.getTextWidthInPixels("100.00", vf58) <= maxColW) {
                        chosenMetric = vf58;
                    }
                }
            } catch (e) {
                chosenMetric = null;
            }
        }
        if (chosenMetric != null) {
            metricFont = chosenMetric;
        } else if (dc.getTextWidthInPixels("100.00", Graphics.FONT_NUMBER_MEDIUM) <= maxColW) {
            metricFont = Graphics.FONT_NUMBER_MEDIUM;
        } else {
            metricFont = Graphics.FONT_NUMBER_MILD;
        }

        transCountdownFont = Graphics.FONT_NUMBER_THAI_HOT;
        transDistFont = Graphics.FONT_NUMBER_MILD;
        transLetterFont = loadVectorFont(["RobotoCondensedBold", "Swiss721Bold"], 64, Graphics.FONT_LARGE);

        isReady = true;
    }

    private function loadVectorFont(
        faces as Array<String>,
        baseSize as Number,
        fallback as Graphics.FontType
    ) as Graphics.FontType {
        if (Graphics has :getVectorFont) {
            try {
                var vf = Graphics.getVectorFont({
                    :face => faces,
                    :size => Math.round(baseSize.toFloat() * scale).toNumber()
                });
                if (vf != null) {
                    return vf;
                }
            } catch (e) {
                return fallback;
            }
        }
        return fallback;
    }

    //! Draws text centered at (centerX, centerY) using boldFont ONLY for digit runs.
    private function drawMixedDigitText(
        dc as Graphics.Dc,
        centerX as Number,
        centerY as Number,
        text as String,
        regFont as Graphics.FontType,
        boldFont as Graphics.FontType,
        color as Number
    ) as Void {
        var chars = text.toCharArray();
        var n = chars.size();
        if (n == 0) {
            return;
        }

        var runs = [] as Array<String>;
        var runIsDigit = [] as Array<Boolean>;
        var cur = "";
        var curDigit = (chars[0] >= '0' && chars[0] <= '9');

        for (var i = 0; i < n; i++) {
            var ch = chars[i];
            var isD = (ch >= '0' && ch <= '9');
            if (isD != curDigit && cur.length() > 0) {
                runs.add(cur);
                runIsDigit.add(curDigit);
                cur = "";
                curDigit = isD;
            }
            cur = cur + ch.toString();
        }
        if (cur.length() > 0) {
            runs.add(cur);
            runIsDigit.add(curDigit);
        }

        var totalW = 0;
        var widths = new Array<Number>[runs.size()];
        for (var i = 0; i < runs.size(); i++) {
            var f = runIsDigit[i] ? boldFont : regFont;
            var w = dc.getTextWidthInPixels(runs[i], f);
            widths[i] = w;
            totalW += w;
        }

        var x = centerX - (totalW / 2);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < runs.size(); i++) {
            var f = runIsDigit[i] ? boldFont : regFont;
            dc.drawText(
                x,
                centerY,
                f,
                runs[i],
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
            );
            x += widths[i];
        }
    }

    private function precomputeContouredInnerTrack(hexBotY as Number, pillTopY as Number) as Void {
        innerBasePenW = (scale >= 0.8f) ? 2 : 1;
        innerProgPenW = Math.round(6.0f * scale).toNumber();
        if (innerProgPenW < 4) {
            innerProgPenW = 4;
        }
        var halfProg = innerProgPenW.toFloat() / 2.0f;
        var blackGap = 4.0f * scale;

        var rInner = 162.0f * scale;
        var shelfTopY = hexBotY.toFloat() + blackGap + halfProg;
        var shelfBotY = pillTopY.toFloat() - blackGap - halfProg;
        var dTop = cy.toFloat() - shelfTopY;
        var dBot = shelfBotY - cy.toFloat();

        var rfTop = 22.0f * scale;
        var rfBot = 20.0f * scale;

        var radToDeg = 180.0f / Math.PI.toFloat();
        var degToRad = Math.PI.toFloat() / 180.0f;

        // Top C1-tangent fillet geometry: fxTop^2 + (dTop - rfTop)^2 = (rInner - rfTop)^2
        var cTopDiff = rInner - rfTop;
        var dTopDiff = dTop - rfTop;
        var fxTopSq = (cTopDiff * cTopDiff) - (dTopDiff * dTopDiff);
        var fxTop = (fxTopSq > 0.0f) ? Math.sqrt(fxTopSq).toFloat() : 0.0f;
        var thetaTopRad = Math.atan2(fxTop, dTopDiff).toFloat();
        var thetaTopDeg = thetaTopRad * radToDeg;

        // Bottom C1-tangent fillet geometry
        var cBotDiff = rInner - rfBot;
        var dBotDiff = dBot - rfBot;
        var fxBotSq = (cBotDiff * cBotDiff) - (dBotDiff * dBotDiff);
        var fxBot = (fxBotSq > 0.0f) ? Math.sqrt(fxBotSq).toFloat() : 0.0f;
        var thetaBotRad = Math.atan2(fxBot, dBotDiff).toFloat();
        var thetaBotDeg = thetaBotRad * radToDeg;

        var fcx = cx.toFloat();
        var fcy = cy.toFloat();

        // Build 9 analytical primitives clockwise from 12:00
        primType = [
            PRIM_LINE, // 0: top-right half-shelf
            PRIM_ARC,  // 1: top-right fillet
            PRIM_ARC,  // 2: right main arc
            PRIM_ARC,  // 3: bottom-right fillet
            PRIM_LINE, // 4: bottom full shelf
            PRIM_ARC,  // 5: bottom-left fillet
            PRIM_ARC,  // 6: left main arc
            PRIM_ARC,  // 7: top-left fillet
            PRIM_LINE  // 8: top-left half-shelf
        ] as Array<Number>;

        primX1 = [
            fcx,
            fcx + fxTop,
            fcx,
            fcx + fxBot,
            fcx + fxBot,
            fcx - fxBot,
            fcx,
            fcx - fxTop,
            fcx - fxTop
        ] as Array<Float>;

        primY1 = [
            shelfTopY,
            fcy - dTopDiff,
            fcy,
            fcy + dBotDiff,
            shelfBotY,
            fcy + dBotDiff,
            fcy,
            fcy - dTopDiff,
            shelfTopY
        ] as Array<Float>;

        primX2 = [
            fcx + fxTop,
            0.0f,
            0.0f,
            0.0f,
            fcx - fxBot,
            0.0f,
            0.0f,
            0.0f,
            fcx
        ] as Array<Float>;

        primY2 = [
            shelfTopY,
            0.0f,
            0.0f,
            0.0f,
            shelfBotY,
            0.0f,
            0.0f,
            0.0f,
            shelfTopY
        ] as Array<Float>;

        primRadius = [
            0.0f,
            rfTop,
            rInner,
            rfBot,
            0.0f,
            rfBot,
            rInner,
            rfTop,
            0.0f
        ] as Array<Float>;

        primStartCompass = [
            0.0f,
            0.0f,
            thetaTopDeg,
            180.0f - thetaBotDeg,
            0.0f,
            180.0f,
            180.0f + thetaBotDeg,
            360.0f - thetaTopDeg,
            0.0f
        ] as Array<Float>;

        primEndCompass = [
            0.0f,
            thetaTopDeg,
            180.0f - thetaBotDeg,
            180.0f,
            0.0f,
            180.0f + thetaBotDeg,
            360.0f - thetaTopDeg,
            360.0f,
            0.0f
        ] as Array<Float>;

        var lengths = [
            fxTop,
            rfTop * thetaTopRad,
            rInner * ((180.0f - thetaTopDeg - thetaBotDeg) * degToRad),
            rfBot * thetaBotRad,
            2.0f * fxBot,
            rfBot * thetaBotRad,
            rInner * ((180.0f - thetaTopDeg - thetaBotDeg) * degToRad),
            rfTop * thetaTopRad,
            fxTop
        ] as Array<Float>;

        var totalLen = 0.0f;
        for (var i = 0; i < lengths.size(); i++) {
            totalLen += lengths[i];
        }
        if (totalLen <= 0.0f) {
            totalLen = 1.0f;
        }

        primSStart = new Array<Float>[lengths.size()];
        primSEnd = new Array<Float>[lengths.size()];
        var acc = 0.0f;
        for (var i = 0; i < lengths.size(); i++) {
            primSStart[i] = acc / totalLen;
            acc += lengths[i];
            primSEnd[i] = acc / totalLen;
        }
    }

    //! Converts clockwise compass degrees (0=12:00) to Monkey C math degrees (0=3:00, CCW).
    private function compassToCiq(compassDeg as Float) as Float {
        var d = 90.0f - compassDeg;
        while (d < 0.0f) {
            d += 360.0f;
        }
        while (d >= 360.0f) {
            d -= 360.0f;
        }
        return d;
    }

    private function drawSafeArc(
        dc as Graphics.Dc,
        arcCx as Float,
        arcCy as Float,
        r as Float,
        startCompass as Float,
        endCompass as Float
    ) as Void {
        var span = endCompass - startCompass;
        if (span < 1.0f) {
            return;
        }
        var intStart = Math.round(compassToCiq(startCompass)).toNumber() % 360;
        var intEnd = Math.round(compassToCiq(endCompass)).toNumber() % 360;
        if (intStart == intEnd) {
            return;
        }
        dc.drawArc(
            Math.round(arcCx).toNumber(),
            Math.round(arcCy).toNumber(),
            Math.round(r).toNumber(),
            Graphics.ARC_CLOCKWISE,
            intStart,
            intEnd
        );
    }

    public function drawMainDashboard(
        dc as Graphics.Dc,
        engine as RaceStateEngine,
        hrValue as Number?,
        hrColor as Number
    ) as Void {
        dc.setColor(C_BLACK, C_BLACK);
        dc.clear();

        // 1. Outer segmented macro-cycle ring
        drawOuterRing(dc, engine);

        // 2. Inner contoured progress ring (thin gray base + thick orange progress)
        drawInnerProgressRing(dc, engine.getProgressFraction());

        // 3. Top hexagon and bottom oval pill badges
        var topText = engine.getTopHexText();
        var lapText = engine.getCurrentLapNumber().toString();
        drawBadges(dc, topText, lapText);

        // 4. Upper status block
        var status = engine.getUpperStatusInfo();
        drawUpperStatus(
            dc,
            status[:text] as String,
            status[:isPill] as Boolean,
            status[:accentColor] as Number
        );

        // 5. Middle row: PACE | DIST (with optional speed-creep orange tint)
        var paceStr = RollingPaceBuffer.formatPace(engine.paceBuffer.getSmoothedPaceSecPerKm());
        var paceColor = engine.isSpeedCreepActive() ? C_PACE_AMBER : C_WHITE;
        var distStr = engine.getCalculatedDistanceKm().format("%.2f");
        drawMiddleMetrics(dc, paceStr, paceColor, distStr);

        // 6. Bottom row: optional signed Time Delta + solid Heart icon & HR
        var deltaSec = engine.getTimeDeltaSec();
        drawBottomRow(dc, deltaSec, engine.config.enableTimeDelta, hrValue, hrColor);

        // 7. Optional transient banner overlay (Missed Lap / Auto-Correction / Transition Skipped)
        if (engine.bannerType != RaceStateEngine.BANNER_NONE) {
            drawBannerOverlay(dc, engine);
        }
    }

    private function drawOuterRing(dc as Graphics.Dc, engine as RaceStateEngine) as Void {
        var visibleCount = engine.getVisibleSegmentCount();
        if (visibleCount > segCount) {
            visibleCount = segCount;
        }
        var activeIdx = engine.getActiveSegmentIndex();
        var fillFrac = engine.getActiveSegmentFillFraction();
        var activeColor = engine.getActiveSegmentColor();

        dc.setPenWidth(outerPenW);
        var fcx = cx.toFloat();
        var fcy = cy.toFloat();
        var fr = rOuterMid.toFloat();

        for (var i = 0; i < visibleCount; i++) {
            var sDeg = segStartCompass[i];
            var eDeg = segEndCompass[i];
            if (i < activeIdx) {
                dc.setColor(C_SEG_GREEN, C_BLACK);
                drawSafeArc(dc, fcx, fcy, fr, sDeg, eDeg);
            } else if (i == activeIdx) {
                // Draw gray base for unfilled remainder, then proportional clockwise fill
                dc.setColor(C_GRAY_TRACK, C_BLACK);
                drawSafeArc(dc, fcx, fcy, fr, sDeg, eDeg);
                if (fillFrac > 0.005f) {
                    var fillEnd = sDeg + ((eDeg - sDeg) * fillFrac);
                    dc.setColor(activeColor, C_BLACK);
                    drawSafeArc(dc, fcx, fcy, fr, sDeg, fillEnd);
                }
            } else {
                dc.setColor(C_GRAY_TRACK, C_BLACK);
                drawSafeArc(dc, fcx, fcy, fr, sDeg, eDeg);
            }
        }
    }

    private function drawInnerProgressRing(dc as Graphics.Dc, progressFrac as Float) as Void {
        // Thin gray base track (full 360 contoured)
        dc.setPenWidth(innerBasePenW);
        dc.setColor(C_GRAY_TRACK, C_BLACK);
        for (var i = 0; i < primType.size(); i++) {
            drawInnerPrimitive(dc, i, 1.0f);
        }

        // Thick orange progress overlay clockwise from 12:00
        if (progressFrac <= 0.001f) {
            return;
        }
        var clamped = (progressFrac > 1.0f) ? 1.0f : progressFrac;
        dc.setPenWidth(innerProgPenW);
        dc.setColor(C_ORANGE, C_BLACK);
        for (var i = 0; i < primType.size(); i++) {
            var s0 = primSStart[i];
            var s1 = primSEnd[i];
            if (clamped <= s0) {
                break;
            }
            if (clamped >= s1) {
                drawInnerPrimitive(dc, i, 1.0f);
            } else {
                var span = s1 - s0;
                var localFrac = (span > 0.0f) ? ((clamped - s0) / span) : 0.0f;
                drawInnerPrimitive(dc, i, localFrac);
                break;
            }
        }
    }

    private function drawInnerPrimitive(dc as Graphics.Dc, idx as Number, localFrac as Float) as Void {
        if (localFrac <= 0.002f) {
            return;
        }
        if (primType[idx] == PRIM_LINE) {
            var x1 = primX1[idx];
            var y1 = primY1[idx];
            var x2 = x1 + ((primX2[idx] - x1) * localFrac);
            var y2 = y1 + ((primY2[idx] - y1) * localFrac);
            dc.drawLine(
                Math.round(x1).toNumber(),
                Math.round(y1).toNumber(),
                Math.round(x2).toNumber(),
                Math.round(y2).toNumber()
            );
        } else {
            var a0 = primStartCompass[idx];
            var a1 = a0 + ((primEndCompass[idx] - a0) * localFrac);
            drawSafeArc(dc, primX1[idx], primY1[idx], primRadius[idx], a0, a1);
        }
    }

    private function drawBadges(dc as Graphics.Dc, topText as String, lapText as String) as Void {
        // Top hexagon (#005500) + white text (digits bold)
        dc.setColor(C_HEX_GREEN, C_BLACK);
        dc.fillPolygon(hexPoints);
        drawMixedDigitText(dc, cx, hexCenterY, topText, hexRegFont, hexBoldFont, C_WHITE);

        // Bottom oval pill (darker orange for higher contrast with white digits)
        dc.setColor(C_PILL_ORANGE, C_BLACK);
        dc.fillRoundedRectangle(pillLeft, pillTop, pillWidth, pillHeight, pillCornerR);
        dc.setColor(C_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            pillCenterY,
            pillFont,
            lapText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }

    private function drawUpperStatus(
        dc as Graphics.Dc,
        text as String,
        isPill as Boolean,
        accentColor as Number
    ) as Void {
        if (isPill) {
            var textW = measureMixedDigitWidth(dc, text, statusRegFont, statusBoldFont);
            var padX = Math.round(36.0f * scale).toNumber();
            var pillW = textW + padX;
            var maxPillW = Math.round(240.0f * scale).toNumber();
            if (pillW > maxPillW) {
                pillW = maxPillW;
            }
            var px = cx - (pillW / 2);
            var py = statusY - (statusPillH / 2);
            dc.setColor(accentColor, C_BLACK);
            dc.fillRoundedRectangle(px, py, pillW, statusPillH, statusPillH / 2);
            drawMixedDigitText(dc, cx, statusY, text, statusRegFont, statusBoldFont, C_BLACK);
        } else {
            drawMixedDigitText(dc, cx, statusY, text, statusRegFont, statusBoldFont, accentColor);
        }
    }

    private function measureMixedDigitWidth(
        dc as Graphics.Dc,
        text as String,
        regFont as Graphics.FontType,
        boldFont as Graphics.FontType
    ) as Number {
        var chars = text.toCharArray();
        var n = chars.size();
        if (n == 0) {
            return 0;
        }
        var totalW = 0;
        var cur = "";
        var curDigit = (chars[0] >= '0' && chars[0] <= '9');
        for (var i = 0; i < n; i++) {
            var ch = chars[i];
            var isD = (ch >= '0' && ch <= '9');
            if (isD != curDigit && cur.length() > 0) {
                totalW += dc.getTextWidthInPixels(cur, curDigit ? boldFont : regFont);
                cur = "";
                curDigit = isD;
            }
            cur = cur + ch.toString();
        }
        if (cur.length() > 0) {
            totalW += dc.getTextWidthInPixels(cur, curDigit ? boldFont : regFont);
        }
        return totalW;
    }

    private function drawMiddleMetrics(
        dc as Graphics.Dc,
        paceStr as String,
        paceColor as Number,
        distStr as String
    ) as Void {
        var leftColX = cx - Math.round(70.0f * scale).toNumber();
        var rightColX = cx + Math.round(70.0f * scale).toNumber();

        // Thin vertical divider (#555555, 1px)
        dc.setPenWidth(1);
        dc.setColor(C_GRAY_TRACK, C_BLACK);
        dc.drawLine(cx, dividerTopY, cx, dividerBotY);

        // Headers (unchanged compact XTINY gray)
        dc.setColor(C_LABEL_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            leftColX,
            metricHeaderY,
            Graphics.FONT_XTINY,
            "PACE",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.drawText(
            rightColX,
            metricHeaderY,
            Graphics.FONT_XTINY,
            "DIST",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        // Values
        dc.setColor(paceColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            leftColX,
            metricValueY,
            metricFont,
            paceStr,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.setColor(C_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            rightColX,
            metricValueY,
            metricFont,
            distStr,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }

    private function drawBottomRow(
        dc as Graphics.Dc,
        deltaSec as Float?,
        showDelta as Boolean,
        hrValue as Number?,
        hrColor as Number
    ) as Void {
        var hrText = (hrValue != null && hrValue > 0) ? hrValue.toString() : "--";
        var hrTextW = dc.getTextWidthInPixels(hrText, bottomFont);
        var heartW = Math.round(17.0f * scale).toNumber();
        var heartGap = Math.round(4.0f * scale).toNumber();
        var totalHrW = heartW + heartGap + hrTextW;

        if (!showDelta) {
            var hrStartX = cx - (totalHrW / 2);
            drawHeartIcon(dc, hrStartX + (heartW / 2), bottomRowY, hrColor);
            dc.setColor(hrColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(
                hrStartX + heartW + heartGap,
                bottomRowY,
                bottomFont,
                hrText,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
            );
            return;
        }

        // Left: signed Time Delta (use sans font so '+' always renders cleanly)
        var deltaStr = (deltaSec != null) ? RaceStateEngine.formatTimeDelta(deltaSec) : "--:--";
        var deltaColor = C_WHITE;
        if (deltaSec != null) {
            var rounded = Math.round(deltaSec).toNumber();
            if (rounded > 0) {
                deltaColor = C_DELTA_POS;
            } else if (rounded < 0) {
                deltaColor = C_DELTA_NEG;
            }
        }
        var deltaX = cx - Math.round(68.0f * scale).toNumber();
        dc.setColor(deltaColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            deltaX,
            bottomRowY,
            bottomFont,
            deltaStr,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        // Right: solid Heart icon + HR number
        var hrCenterX = cx + Math.round(68.0f * scale).toNumber();
        var hrLeftX = hrCenterX - (totalHrW / 2);
        drawHeartIcon(dc, hrLeftX + (heartW / 2), bottomRowY, hrColor);
        dc.setColor(hrColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            hrLeftX + heartW + heartGap,
            bottomRowY,
            bottomFont,
            hrText,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }

    private function drawHeartIcon(dc as Graphics.Dc, hcx as Number, hcy as Number, color as Number) as Void {
        var r = Math.round(5.0f * scale).toNumber();
        if (r < 3) {
            r = 3;
        }
        var lobeOffsetX = Math.round(4.0f * scale).toNumber();
        var lobeY = hcy - Math.round(3.0f * scale).toNumber();
        var botY = hcy + Math.round(8.0f * scale).toNumber();
        var triHalfW = Math.round(8.5f * scale).toNumber();

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(hcx - lobeOffsetX, lobeY, r);
        dc.fillCircle(hcx + lobeOffsetX, lobeY, r);
        dc.fillPolygon([
            [hcx - triHalfW, lobeY + 1],
            [hcx + triHalfW, lobeY + 1],
            [hcx, botY]
        ] as Array<Graphics.Point2D>);
    }

    //! AMOLED Dark Transition Overlay (overrides solid fill from example05-transition_B).
    public function drawTransitionOverlay(dc as Graphics.Dc, engine as RaceStateEngine) as Void {
        var isB = (engine.state == RaceStateEngine.STATE_TRANSITION_B);
        var accent = isB ? C_LILAC : C_CYAN;
        var letter = isB ? "B" : "A";
        var msg = isB ? engine.config.transitionBMsg : engine.config.transitionAMsg;
        var countdown = RaceStateEngine.formatCountdown(engine.getTransitionRemainingSec());
        var distStr = engine.getCalculatedDistanceKm().format("%.2f");

        dc.setColor(C_BLACK, C_BLACK);
        dc.clear();

        // Thick solid circular outer border at R = screenRadius - penWidth / 2
        var borderW = Math.round(18.0f * scale).toNumber();
        var borderR = screenRadius - (borderW / 2);
        dc.setPenWidth(borderW);
        dc.setColor(accent, C_BLACK);
        dc.drawCircle(cx, cy, borderR);

        // Centered stacked typography matching example05-transition_B hierarchy & spacing
        dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            Math.round(70.0f * scale).toNumber(),
            transLetterFont,
            letter,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.drawText(
            cx,
            Math.round(118.0f * scale).toNumber(),
            Graphics.FONT_LARGE,
            "Transition",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.drawText(
            cx,
            Math.round(162.0f * scale).toNumber(),
            Graphics.FONT_SMALL,
            msg,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.drawText(
            cx,
            Math.round(238.0f * scale).toNumber(),
            transCountdownFont,
            countdown,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.drawText(
            cx,
            Math.round(332.0f * scale).toNumber(),
            transDistFont,
            distStr,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }

    //! Clean Pre-Start ("READY") configuration verification screen.
    public function drawPreStartScreen(dc as Graphics.Dc, engine as RaceStateEngine) as Void {
        var cfg = engine.config;
        dc.setColor(C_BLACK, C_BLACK);
        dc.clear();

        // Thin outer ring frame
        dc.setPenWidth(Math.round(6.0f * scale).toNumber());
        dc.setColor(C_HEX_GREEN, C_BLACK);
        dc.drawCircle(cx, cy, screenRadius - Math.round(10.0f * scale).toNumber());

        dc.setColor(C_DELTA_POS, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            Math.round(88.0f * scale).toNumber(),
            Graphics.FONT_LARGE,
            "READY",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );

        var line1 = cfg.totalDistanceKm.format("%.1f") + "k | " +
                    Math.round(cfg.lapDistanceMeters).toNumber().toString() + "m";
        var line2 = cfg.totalLaps.toString() + " Laps | " +
                    cfg.lapsPerMicroCycle.toString() + "x" + cfg.microCyclesPerMacro.toString();
        var line3 = "Off: " + Math.round(cfg.startOffsetMeters).toNumber().toString() +
                    "m | G2T: " + Math.round(cfg.gateToTableDistanceMeters).toNumber().toString() + "m";
        var line4 = "A: " + RaceStateEngine.formatCountdown(cfg.transitionASec) +
                    " | B: " + RaceStateEngine.formatCountdown(cfg.transitionBSec);
        var line5 = "Target " + cfg.targetFinishTime;

        dc.setColor(C_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Math.round(146.0f * scale).toNumber(), Graphics.FONT_SMALL, line1,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.drawText(cx, Math.round(186.0f * scale).toNumber(), Graphics.FONT_SMALL, line2,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(C_LABEL_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Math.round(234.0f * scale).toNumber(), Graphics.FONT_XTINY, line3,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(C_CYAN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Math.round(274.0f * scale).toNumber(), Graphics.FONT_SMALL, line4,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(C_ORANGE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Math.round(320.0f * scale).toNumber(), Graphics.FONT_SMALL, line5,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(C_LABEL_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, Math.round(358.0f * scale).toNumber(), Graphics.FONT_XTINY, "v" + APP_VERSION,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    //! Centered high-contrast transient banner on #000000 over the middle row.
    private function drawBannerOverlay(dc as Graphics.Dc, engine as RaceStateEngine) as Void {
        var borderColor = C_ORANGE;
        if (engine.bannerType == RaceStateEngine.BANNER_MISSED_LAP) {
            borderColor = C_DELTA_NEG;
        } else if (engine.bannerType == RaceStateEngine.BANNER_AUTOCORRECT) {
            borderColor = C_DELTA_POS;
        } else if (engine.bannerType == RaceStateEngine.BANNER_TRANS_SKIPPED) {
            borderColor = C_CYAN;
        }

        var boxW = Math.round(276.0f * scale).toNumber();
        var boxH = Math.round(108.0f * scale).toNumber();
        var bx = cx - (boxW / 2);
        var by = cy - (boxH / 2);
        var rad = Math.round(18.0f * scale).toNumber();

        dc.setColor(C_BLACK, C_BLACK);
        dc.fillRoundedRectangle(bx, by, boxW, boxH, rad);
        dc.setPenWidth(Math.round(4.0f * scale).toNumber());
        dc.setColor(borderColor, C_BLACK);
        dc.drawRoundedRectangle(bx, by, boxW, boxH, rad);

        dc.setColor(borderColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            cy - Math.round(22.0f * scale).toNumber(),
            Graphics.FONT_MEDIUM,
            engine.bannerLine1,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
        dc.setColor(C_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            cx,
            cy + Math.round(22.0f * scale).toNumber(),
            Graphics.FONT_SMALL,
            engine.bannerLine2,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER
        );
    }
}
