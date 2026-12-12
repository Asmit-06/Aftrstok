import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/tokens.dart';

/// Projects the authoritative GeoJSON `LineString` (`geometry`) and per-stop
/// `lat`/`lng` coordinates returned by `GET /orders/{id}/route`.
class RouteSchematic extends StatelessWidget {
  const RouteSchematic({
    super.key,
    this.geometry,
    this.stops = const [],
  });

  final Map<String, dynamic>? geometry;
  final List<Map<String, dynamic>> stops;

  static List<(double lng, double lat)> extractLineCoords(
    Map<String, dynamic>? geometry,
  ) {
    final raw = geometry?['coordinates'];
    if (raw is! List) return const [];
    final pts = <(double, double)>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        final lng = toNum(item[0])?.toDouble();
        final lat = toNum(item[1])?.toDouble();
        if (lng != null && lat != null && lng.isFinite && lat.isFinite) {
          pts.add((lng, lat));
        }
      }
    }
    return pts;
  }

  static List<({double lng, double lat, int seq, bool collected})> extractStops(
    List<Map<String, dynamic>> stops,
  ) {
    final out = <({double lng, double lat, int seq, bool collected})>[];
    for (var i = 0; i < stops.length; i++) {
      final s = stops[i];
      final lat = toNum(s['lat'])?.toDouble();
      final lng = toNum(s['lng'])?.toDouble();
      if (lat != null && lng != null && lat.isFinite && lng.isFinite) {
        final seq = toNum(s['sequence_no'] ?? s['stop_no'])?.toInt() ?? (i + 1);
        out.add((
          lng: lng,
          lat: lat,
          seq: seq,
          collected: s['picked_up_at'] != null,
        ));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = LKColors.active;
    final lineCoords = extractLineCoords(geometry);
    final stopCoords = extractStops(stops);

    if (lineCoords.isEmpty && stopCoords.isEmpty) {
      return Container(
        height: 220,
        width: double.infinity,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(LKRadius.card),
          border: Border.all(color: c.hairline, width: 1),
        ),
        child: Text(
          'No route geometry returned for this order.',
          style: lkMonoText(size: 12, color: c.muted),
        ),
      );
    }

    return Container(
      height: 220,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: c.hairline, width: 1),
      ),
      child: CustomPaint(
        painter: RealRoutePainter(
          palette: c,
          lineCoords: lineCoords,
          stopCoords: stopCoords,
        ),
      ),
    );
  }
}

class RealRoutePainter extends CustomPainter {
  const RealRoutePainter({
    required this.palette,
    required this.lineCoords,
    required this.stopCoords,
  });

  final LKColors palette;
  final List<(double lng, double lat)> lineCoords;
  final List<({double lng, double lat, int seq, bool collected})> stopCoords;

  /// Projects real `(lng, lat)` points into canvas `Offset`s with cosine
  /// latitude scaling, exact aspect ratio, and 12px outer padding (plus marker
  /// radius clearance so pins never clip at the border).
  static ({
    List<Offset> line,
    List<({Offset offset, int seq, bool collected})> stops,
    Offset? destination,
  }) project({
    required Size size,
    required List<(double lng, double lat)> lineCoords,
    required List<({double lng, double lat, int seq, bool collected})>
        stopCoords,
    double padding = 12.0,
  }) {
    final all = <(double lng, double lat)>[
      ...lineCoords,
      for (final s in stopCoords) (s.lng, s.lat),
    ];
    if (all.isEmpty) {
      return (line: const [], stops: const [], destination: null);
    }

    var minLng = all.first.$1;
    var maxLng = all.first.$1;
    var minLat = all.first.$2;
    var maxLat = all.first.$2;
    for (final p in all.skip(1)) {
      if (p.$1 < minLng) minLng = p.$1;
      if (p.$1 > maxLng) maxLng = p.$1;
      if (p.$2 < minLat) minLat = p.$2;
      if (p.$2 > maxLat) maxLat = p.$2;
    }

    final midLatRad = ((minLat + maxLat) / 2.0) * (math.pi / 180.0);
    final cosLat = math.cos(midLatRad).abs().clamp(0.15, 1.0);

    final rawWidth = (maxLng - minLng) * cosLat;
    final rawHeight = maxLat - minLat;

    // 12px structural padding + 10px marker radius so stop pins stay inside.
    final inset = padding + 10.0;
    final availW = math.max(1.0, size.width - inset * 2);
    final availH = math.max(1.0, size.height - inset * 2);

    final double scale;
    if (rawWidth < 1e-9 && rawHeight < 1e-9) {
      scale = 1.0;
    } else if (rawWidth < 1e-9) {
      scale = availH / rawHeight;
    } else if (rawHeight < 1e-9) {
      scale = availW / rawWidth;
    } else {
      scale = math.min(availW / rawWidth, availH / rawHeight);
    }

    final drawnW = rawWidth * scale;
    final drawnH = rawHeight * scale;
    final originX = inset + (availW - drawnW) / 2.0;
    final originY = inset + (availH - drawnH) / 2.0;

    Offset mapPoint(double lng, double lat) {
      final x = originX + (lng - minLng) * cosLat * scale;
      final y = originY + (maxLat - lat) * scale;
      return Offset(x, y);
    }

    final projectedLine = [
      for (final p in lineCoords) mapPoint(p.$1, p.$2),
    ];
    final projectedStops = [
      for (final s in stopCoords)
        (
          offset: mapPoint(s.lng, s.lat),
          seq: s.seq,
          collected: s.collected,
        ),
    ];
    final destination =
        projectedLine.isNotEmpty ? projectedLine.last : null;

    return (
      line: projectedLine,
      stops: projectedStops,
      destination: destination,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle coordinate grid lines so spatial orientation is legible.
    final gridPaint = Paint()
      ..color = palette.hairline.withValues(alpha: 0.65)
      ..strokeWidth = 1.0;
    for (var i = 1; i <= 3; i++) {
      final y = size.height * (i / 4);
      final x = size.width * (i / 4);
      canvas.drawLine(Offset(12, y), Offset(size.width - 12, y), gridPaint);
      canvas.drawLine(Offset(x, 12), Offset(x, size.height - 12), gridPaint);
    }

    final projected = project(
      size: size,
      lineCoords: lineCoords,
      stopCoords: stopCoords,
      padding: 12.0,
    );

    if (projected.line.length >= 2) {
      final path = Path()
        ..moveTo(projected.line.first.dx, projected.line.first.dy);
      for (final pt in projected.line.skip(1)) {
        path.lineTo(pt.dx, pt.dy);
      }
      final routePaint = Paint()
        ..color = palette.brand
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(path, routePaint);
    }

    // Destination pin (buyer facility at the terminal LineString coordinate).
    if (projected.destination != null) {
      final dest = projected.destination!;
      final factoryRect = Rect.fromCenter(center: dest, width: 16, height: 16);
      canvas.drawRRect(
        RRect.fromRectAndRadius(factoryRect, const Radius.circular(3)),
        Paint()
          ..color = palette.brand
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(factoryRect, const Radius.circular(3)),
        Paint()
          ..color = palette.surface1
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke,
      );
    }

    // Numbered kitchen stop markers at their real lat/lng coordinates.
    for (final stop in projected.stops) {
      final ringColor = stop.collected ? palette.verified : palette.brand;
      final fillColor =
          stop.collected ? palette.verifiedTint : palette.surface1;
      canvas.drawCircle(
        stop.offset,
        10.0,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        stop.offset,
        10.0,
        Paint()
          ..color = ringColor
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: '${stop.seq}',
          style: lkMonoText(
            size: 10,
            weight: FontWeight.w600,
            height: 1.0,
            color: palette.primaryText,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          stop.offset.dx - tp.width / 2,
          stop.offset.dy - tp.height / 2,
        ),
      );
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant RealRoutePainter oldDelegate) =>
      oldDelegate.palette.isDark != palette.isDark ||
      oldDelegate.lineCoords.length != lineCoords.length ||
      oldDelegate.stopCoords.length != stopCoords.length ||
      !_sameCoords(oldDelegate.lineCoords, lineCoords) ||
      !_sameStops(oldDelegate.stopCoords, stopCoords);

  static bool _sameCoords(
    List<(double, double)> a,
    List<(double, double)> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].$1 != b[i].$1 || a[i].$2 != b[i].$2) return false;
    }
    return true;
  }

  static bool _sameStops(
    List<({double lng, double lat, int seq, bool collected})> a,
    List<({double lng, double lat, int seq, bool collected})> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].lng != b[i].lng ||
          a[i].lat != b[i].lat ||
          a[i].seq != b[i].seq ||
          a[i].collected != b[i].collected) {
        return false;
      }
    }
    return true;
  }
}
