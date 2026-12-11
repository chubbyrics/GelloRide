import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as g;
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';
import '../services/geo.dart';

/// Google Maps when an API key was built in, otherwise OpenStreetMap.
class RideMap extends StatefulWidget {
  const RideMap({
    super.key,
    required this.from,
    required this.to,
    required this.route,
    this.onTap,
    this.driver,
    this.fit,
    this.fitToken = 0,
  });

  final LatLng? from;
  final LatLng? to;
  final List<LatLng>? route;
  final ValueChanged<LatLng>? onTap;

  /// Where the rider is, when tracking.
  final LatLng? driver;

  /// Points to bring into view whenever [fitToken] changes.
  final List<LatLng>? fit;
  final int fitToken;

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  static const _maasin = LatLng(10.1335, 124.8449);

  final _osm = MapController();
  g.GoogleMapController? _google;

  @override
  void didUpdateWidget(RideMap old) {
    super.didUpdateWidget(old);
    if (old.fitToken != widget.fitToken && widget.fit != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _fitPoints(widget.fit!),
      );
      return;
    }
    if (old.from != widget.from ||
        old.to != widget.to ||
        old.route != widget.route) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus(old));
    }
  }

  @override
  void dispose() {
    _osm.dispose();
    super.dispose();
  }

  void _fitPoints(List<LatLng> points) {
    if (!mounted || points.isEmpty) return;
    if (points.length == 1) {
      if (useGoogleMaps) {
        _google?.animateCamera(
          g.CameraUpdate.newLatLngZoom(_g(points.first), 15),
        );
      } else {
        _osm.move(points.first, 15);
      }
      return;
    }
    if (useGoogleMaps) {
      final lats = points.map((p) => p.latitude).toList()..sort();
      final lngs = points.map((p) => p.longitude).toList()..sort();
      _google?.animateCamera(
        g.CameraUpdate.newLatLngBounds(
          g.LatLngBounds(
            southwest: g.LatLng(lats.first, lngs.first),
            northeast: g.LatLng(lats.last, lngs.last),
          ),
          60,
        ),
      );
    } else {
      _osm.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.all(60),
          maxZoom: 16,
        ),
      );
    }
  }

  void _focus(RideMap old) {
    final route = widget.route;
    if (route != null) return _fitPoints(route);
    final point = widget.from != old.from ? widget.from : widget.to;
    if (point != null) _fitPoints([point]);
  }

  g.LatLng _g(LatLng p) => g.LatLng(p.latitude, p.longitude);

  Marker _pin(LatLng point, Color color) => Marker(
    point: point,
    width: 40,
    height: 40,
    alignment: Alignment.topCenter,
    child: Icon(Icons.location_on, size: 40, color: color),
  );

  Marker _rider(LatLng point) => Marker(
    point: point,
    width: 44,
    height: 44,
    child: const DecoratedBox(
      decoration: BoxDecoration(
        color: Brand.deep,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(blurRadius: 6, color: Colors.black26)],
      ),
      child: Icon(Icons.two_wheeler, color: Colors.white),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final from = widget.from, to = widget.to, route = widget.route;
    final driver = widget.driver;
    if (useGoogleMaps) {
      return g.GoogleMap(
        initialCameraPosition: g.CameraPosition(
          target: _g(from ?? _maasin),
          zoom: 13,
        ),
        onMapCreated: (c) => _google = c,
        onTap: (p) => widget.onTap?.call(LatLng(p.latitude, p.longitude)),
        rotateGesturesEnabled: false,
        markers: {
          if (from != null)
            g.Marker(
              markerId: const g.MarkerId('from'),
              position: _g(from),
              icon: g.BitmapDescriptor.defaultMarkerWithHue(
                g.BitmapDescriptor.hueAzure,
              ),
            ),
          if (to != null)
            g.Marker(
              markerId: const g.MarkerId('to'),
              position: _g(to),
              icon: g.BitmapDescriptor.defaultMarkerWithHue(
                g.BitmapDescriptor.hueOrange,
              ),
            ),
          if (driver != null)
            g.Marker(
              markerId: const g.MarkerId('rider'),
              position: _g(driver),
              infoWindow: const g.InfoWindow(title: 'Your rider'),
              icon: g.BitmapDescriptor.defaultMarkerWithHue(
                g.BitmapDescriptor.hueGreen,
              ),
            ),
        },
        polylines: {
          if (route != null)
            g.Polyline(
              polylineId: const g.PolylineId('route'),
              points: route.map(_g).toList(),
              width: 5,
              color: Brand.blue,
            ),
        },
      );
    }
    return FlutterMap(
      mapController: _osm,
      options: MapOptions(
        initialCenter: from ?? _maasin,
        initialZoom: 13,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onTap: (_, point) => widget.onTap?.call(point),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'ph.gelloride.gelloride',
        ),
        if (route != null)
          PolylineLayer(
            polylines: [
              Polyline(points: route, strokeWidth: 5, color: Brand.blue),
            ],
          ),
        MarkerLayer(
          markers: [
            if (from != null) _pin(from, Brand.blue),
            if (to != null) _pin(to, Brand.accent),
            if (driver != null) _rider(driver),
          ],
        ),
        const SimpleAttributionWidget(
          source: Text('OpenStreetMap contributors'),
        ),
      ],
    );
  }
}
