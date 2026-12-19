import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';

import '../services/live_trains.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import '../widgets/ns_widgets.dart';

/// Free vector maps with no key: https://openfreemap.org
const _styleDark = 'https://tiles.openfreemap.org/styles/dark';
const _styleLight = 'https://tiles.openfreemap.org/styles/positron';

/// Layer ids from those styles that our layers go below, so place names
/// stay on top. If a style lacks the id, MapLibre puts the layer on top.
const _labelsDark = 'highway_name_other';
const _labelsLight = 'waterway_line_label';

const _klSentral = LatLng(3.1340, 101.6865);

class LiveMapScreen extends StatefulWidget {
  /// False while the Live tab is hidden, so the app stops polling.
  final bool active;

  /// A train to select and follow when the map opens.
  final String? focusTripId;

  /// True when opened on its own page (with a back button).
  final bool standalone;

  const LiveMapScreen({
    super.key,
    this.active = true,
    this.focusTripId,
    this.standalone = false,
  });

  @override
  State<LiveMapScreen> createState() => _LiveMapScreenState();
}

class _LiveMapScreenState extends State<LiveMapScreen>
    with SingleTickerProviderStateMixin {
  late final LiveTrains _live = context.read<LiveTrains>();
  MapLibreMapController? _map;
  FrameTicker? _ticker;

  bool _styleReady = false;
  bool _staticAdded = false;
  bool _pushing = false;
  bool _acquired = false;
  bool _is3d = true;
  bool _follow = false;
  bool _focusedOnce = false;
  String? _selected;
  String? _lineFilter;
  DateTime _lastFollowMove = DateTime.fromMillisecondsSinceEpoch(0);
  String? _styleFor; // which style string the layers were added to

  @override
  void initState() {
    super.initState();
    _selected = widget.focusTripId;
    _follow = widget.focusTripId != null;
    _ticker = FrameTicker(
      this,
      (_) => _pushTrains(),
      every: const Duration(milliseconds: 120),
    );
    _live.addListener(_onLiveChanged);
    _syncActive();
  }

  @override
  void didUpdateWidget(covariant LiveMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncActive();
  }

  void _syncActive() {
    if (widget.active && !_acquired) {
      _live.acquire();
      _acquired = true;
    } else if (!widget.active && _acquired) {
      _live.release();
      _acquired = false;
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _map?.onFeatureTapped.remove(_onFeatureTapped);
    _live.removeListener(_onLiveChanged);
    if (_acquired) _live.release();
    super.dispose();
  }

  void _onLiveChanged() {
    if (!mounted) return;
    setState(() {});
    _addStaticLayers();
  }

  // ---------------------------------------------------------------- style

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    _styleReady = false;
    _staticAdded = false;
    final dark = context.isDark;
    final ns = context.ns;
    final below = dark ? _labelsDark : _labelsLight;
    _styleFor = dark ? _styleDark : _styleLight;

    try {
      await map.addImage('ns-arrow', await _arrowPng(), true, 2);
    } catch (e) {
      debugPrint('Arrow image failed: $e');
    }

    // 3D buildings from the OpenMapTiles building layer that OpenFreeMap
    // already serves. Heights grow in as you zoom so the tilt looks calm.
    try {
      await map.addFillExtrusionLayer(
        'openmaptiles',
        'ns-buildings-3d',
        FillExtrusionLayerProperties(
          fillExtrusionColor: dark ? '#1B2338' : '#DCE1EA',
          fillExtrusionOpacity: dark ? 0.9 : 0.8,
          fillExtrusionHeight: [
            'interpolate',
            ['linear'],
            ['zoom'],
            14,
            0,
            15.5,
            [
              'coalesce',
              ['get', 'render_height'],
              6,
            ],
          ],
          fillExtrusionBase: [
            'coalesce',
            ['get', 'render_min_height'],
            0,
          ],
          visibility: _is3d ? 'visible' : 'none',
        ),
        sourceLayer: 'building',
        minzoom: 14,
        belowLayerId: below,
        enableInteraction: false,
      );
    } catch (e) {
      debugPrint('3D buildings failed: $e');
    }

    await map.addGeoJsonSource('ns-trains', _emptyFc);
    await map.addCircleLayer(
      'ns-trains',
      'ns-train-halo',
      CircleLayerProperties(
        circleColor: ['get', 'color'],
        circleOpacity: [
          'case',
          ['get', 'dim'],
          0.0,
          0.28,
        ],
        circleRadius: [
          'case',
          ['get', 'selected'],
          20,
          12,
        ],
        circlePitchAlignment: 'map',
      ),
      enableInteraction: false,
    );
    await map.addSymbolLayer(
      'ns-trains',
      'ns-train-arrow',
      SymbolLayerProperties(
        iconImage: 'ns-arrow',
        iconColor: ['get', 'color'],
        iconRotate: ['get', 'bearing'],
        iconRotationAlignment: 'map',
        iconPitchAlignment: 'map',
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconSize: [
          'case',
          ['get', 'selected'],
          1.2,
          0.9,
        ],
        iconOpacity: [
          'case',
          ['get', 'dim'],
          0.2,
          1.0,
        ],
      ),
      filter: [
        '==',
        ['get', 'hasBearing'],
        true,
      ],
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'ns-trains',
      'ns-train-dot',
      CircleLayerProperties(
        circleColor: ['get', 'color'],
        circleRadius: [
          'case',
          ['get', 'selected'],
          9,
          6.5,
        ],
        circleStrokeColor: ns.text == NsColors.dark.text
            ? '#0A0F1C'
            : '#FFFFFF',
        circleStrokeWidth: 2.5,
        circleOpacity: [
          'case',
          ['get', 'dim'],
          0.25,
          1.0,
        ],
        circleStrokeOpacity: [
          'case',
          ['get', 'dim'],
          0.25,
          1.0,
        ],
        circlePitchAlignment: 'map',
      ),
    );
    await map.addSymbolLayer(
      'ns-trains',
      'ns-train-label',
      SymbolLayerProperties(
        textField: ['get', 'label'],
        textFont: ['Noto Sans Bold'],
        textSize: [
          'case',
          ['get', 'selected'],
          13,
          11,
        ],
        textOffset: [0, -1.7],
        textColor: dark ? '#F2F4F8' : '#0E1526',
        textHaloColor: dark ? '#0A0F1C' : '#FFFFFF',
        textHaloWidth: 1.6,
        textOpacity: [
          'case',
          ['get', 'dim'],
          0.0,
          1.0,
        ],
        textAllowOverlap: false,
      ),
      minzoom: 10.5,
    );

    _styleReady = true;
    await _addStaticLayers();
    await _pushTrains();
  }

  /// Lines and stations. They need the route shapes, which can arrive after
  /// the style does.
  Future<void> _addStaticLayers() async {
    final map = _map;
    if (map == null || !_styleReady || _staticAdded || _live.lines.isEmpty) {
      return;
    }
    _staticAdded = true;
    final dark = context.isDark;
    final below = dark ? _labelsDark : _labelsLight;
    try {
      await map.addGeoJsonSource('ns-routes', _routesFc());
      await map.addGeoJsonSource('ns-stations', _stationsFc());
      await map.addLineLayer(
        'ns-routes',
        'ns-route-glow',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineWidth: [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            4,
            15,
            14,
          ],
          lineBlur: 6,
          lineOpacity: [
            'case',
            ['get', 'dim'],
            0.0,
            dark ? 0.35 : 0.2,
          ],
          lineJoin: 'round',
          lineCap: 'round',
        ),
        belowLayerId: below,
        enableInteraction: false,
      );
      await map.addLineLayer(
        'ns-routes',
        'ns-route',
        LineLayerProperties(
          lineColor: ['get', 'color'],
          lineWidth: [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            1.6,
            15,
            5,
          ],
          lineOpacity: [
            'case',
            ['get', 'dim'],
            0.15,
            1.0,
          ],
          lineJoin: 'round',
          lineCap: 'round',
        ),
        belowLayerId: below,
        enableInteraction: false,
      );
      await map.addCircleLayer(
        'ns-stations',
        'ns-station',
        CircleLayerProperties(
          circleRadius: [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            2,
            15,
            6,
          ],
          circleColor: dark ? '#0A0F1C' : '#FFFFFF',
          circleStrokeColor: ['get', 'color'],
          circleStrokeWidth: 2,
          circleOpacity: [
            'case',
            ['get', 'dim'],
            0.2,
            1.0,
          ],
          circleStrokeOpacity: [
            'case',
            ['get', 'dim'],
            0.2,
            1.0,
          ],
        ),
        belowLayerId: 'ns-train-halo',
        enableInteraction: false,
      );
      await map.addSymbolLayer(
        'ns-stations',
        'ns-station-label',
        SymbolLayerProperties(
          textField: ['get', 'name'],
          textFont: ['Noto Sans Regular'],
          textSize: 11,
          textOffset: [0, 1.3],
          textColor: dark ? '#9AA4B8' : '#586379',
          textHaloColor: dark ? '#0A0F1C' : '#FFFFFF',
          textHaloWidth: 1.4,
          textOpacity: [
            'case',
            ['get', 'dim'],
            0.0,
            1.0,
          ],
        ),
        minzoom: 12,
        belowLayerId: 'ns-train-halo',
        enableInteraction: false,
      );
    } catch (e) {
      debugPrint('Route layers failed: $e');
      _staticAdded = false;
    }
  }

  Future<void> _refreshStatic() async {
    final map = _map;
    if (map == null || !_staticAdded) return;
    try {
      await map.setGeoJsonSource('ns-routes', _routesFc());
      await map.setGeoJsonSource('ns-stations', _stationsFc());
    } catch (_) {}
  }

  // ---------------------------------------------------------------- data

  static const Map<String, dynamic> _emptyFc = {
    'type': 'FeatureCollection',
    'features': <dynamic>[],
  };

  String _lineKey(LineGeometry l) => routeLabel(l.name);

  bool _dimLine(LineGeometry? l) =>
      _lineFilter != null && (l == null || _lineKey(l) != _lineFilter);

  Map<String, dynamic> _routesFc() => {
    'type': 'FeatureCollection',
    'features': [
      for (var i = 0; i < _live.lines.length; i++)
        {
          'type': 'Feature',
          'id': i,
          'properties': {
            'color': _hex(_live.lines[i].color),
            'dim': _dimLine(_live.lines[i]),
          },
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final p in _live.lines[i].track.points) [p.lon, p.lat],
            ],
          },
        },
    ],
  };

  Map<String, dynamic> _stationsFc() {
    final seen = <String>{};
    final features = <Map<String, dynamic>>[];
    for (final l in _live.lines) {
      for (final s in l.shape.stations) {
        final key = '${s.name}|${_lineKey(l)}';
        if (!seen.add(key)) continue;
        features.add({
          'type': 'Feature',
          'id': features.length,
          'properties': {
            'name': titleCase(s.name),
            'color': _hex(l.color),
            'dim': _dimLine(l),
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [s.lon, s.lat],
          },
        });
      }
    }
    return {'type': 'FeatureCollection', 'features': features};
  }

  String _hex(int argb) => LineColors.toHex(Color(argb));

  Future<void> _pushTrains() async {
    final map = _map;
    if (map == null || !_styleReady || _pushing || !widget.active) return;
    _pushing = true;
    try {
      final now = DateTime.now();
      final views = _live.viewsAt(now);
      final features = <Map<String, dynamic>>[];
      for (var i = 0; i < views.length; i++) {
        final v = views[i];
        if (v.lat == 0 && v.lon == 0) continue;
        final color = v.line != null
            ? _hex(v.line!.color)
            : LineColors.toHex(LineColors.fallback);
        features.add({
          'type': 'Feature',
          // The trip id, so a tap on the train hands it straight back.
          'id': v.tripId,
          'properties': {
            'tripId': v.tripId,
            'label': v.trainNumber,
            'color': color,
            'bearing': v.bearing ?? 0,
            'hasBearing': v.bearing != null,
            'selected': v.tripId == _selected,
            'dim': _dimLine(v.line),
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [v.lon, v.lat],
          },
        });
      }
      await map.setGeoJsonSource('ns-trains', {
        'type': 'FeatureCollection',
        'features': features,
      });

      // Open on a focused train once it is known, then keep it in view.
      final sel = _selected == null ? null : _live.viewOf(_selected!, now);
      if (sel != null && (!_focusedOnce || _follow)) {
        final first = !_focusedOnce;
        if (first || now.difference(_lastFollowMove).inMilliseconds > 2500) {
          _focusedOnce = true;
          _lastFollowMove = now;
          await map.animateCamera(
            first
                ? CameraUpdate.newCameraPosition(
                    CameraPosition(
                      target: LatLng(sel.lat, sel.lon),
                      zoom: 14.5,
                      tilt: _is3d ? 55 : 0,
                      bearing: map.cameraPosition?.bearing ?? 0,
                    ),
                  )
                : CameraUpdate.newLatLng(LatLng(sel.lat, sel.lon)),
            duration: Duration(milliseconds: first ? 1400 : 2400),
          );
        }
      }
    } catch (e) {
      debugPrint('Train layer update failed: $e');
    } finally {
      _pushing = false;
    }
  }

  // ---------------------------------------------------------------- input

  /// A tap on a train dot or its label. The map plugin reports taps on
  /// interactive layers here and does not call onMapClick for them.
  void _onFeatureTapped(
    math.Point<double> point,
    LatLng coordinates,
    String id,
    String layerId,
    Annotation? annotation,
  ) {
    if (layerId != 'ns-train-dot' && layerId != 'ns-train-label') return;
    _selectTrain(id.isEmpty ? null : id);
  }

  /// A tap anywhere else on the map clears the selection.
  Future<void> _onMapClick(math.Point<double> point, LatLng _) async {
    if (_selected == null) return;
    await _selectTrain(null);
  }

  Future<void> _selectTrain(String? trip) async {
    final map = _map;
    if (map == null || !mounted) return;
    HapticFeedback.selectionClick();
    setState(() {
      _selected = trip;
      _follow = false;
    });
    if (trip == null) return;
    final v = _live.viewOf(trip, DateTime.now());
    if (v == null) return;
    try {
      await map.animateCamera(
        CameraUpdate.newLatLng(LatLng(v.lat, v.lon)),
        duration: const Duration(milliseconds: 600),
      );
    } catch (e) {
      debugPrint('Camera move failed: $e');
    }
  }

  Future<void> _toggle3d() async {
    final map = _map;
    setState(() => _is3d = !_is3d);
    if (map == null) return;
    try {
      await map.setLayerVisibility('ns-buildings-3d', _is3d);
      final cam = map.cameraPosition;
      await map.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: cam?.target ?? _klSentral,
            zoom: cam?.zoom ?? 12,
            tilt: _is3d ? 55 : 0,
            bearing: _is3d ? (cam?.bearing ?? -12) : 0,
          ),
        ),
        duration: const Duration(milliseconds: 900),
      );
    } catch (_) {}
  }

  void _setFilter(String? key) {
    setState(() => _lineFilter = key);
    _refreshStatic();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final style = context.isDark ? _styleDark : _styleLight;
    if (_styleFor != null && _styleFor != style) {
      // Theme changed: the map reloads the style and calls back again.
      _styleReady = false;
      _staticAdded = false;
      _styleFor = null;
    }
    final now = DateTime.now();
    final views = _live.viewsAt(now);
    final moving = views.where((v) => !_dimLine(v.line)).length;
    final selected = _selected == null ? null : _live.viewOf(_selected!, now);
    final lineKeys = <String, int>{};
    for (final l in _live.lines) {
      lineKeys.putIfAbsent(_lineKey(l), () => l.color);
    }
    final bottomInset = widget.standalone
        ? MediaQuery.paddingOf(context).bottom + 16
        : MediaQuery.paddingOf(context).bottom + 92;

    return Scaffold(
      backgroundColor: ns.ground,
      body: Stack(
        children: [
          MapLibreMap(
            styleString: style,
            initialCameraPosition: const CameraPosition(
              target: _klSentral,
              zoom: 11.3,
              tilt: 50,
              bearing: -12,
            ),
            onMapCreated: (c) {
              _map = c;
              // Taps on the train layers come here, not to onMapClick.
              c.onFeatureTapped.add(_onFeatureTapped);
            },
            onStyleLoadedCallback: _onStyleLoaded,
            onMapClick: _onMapClick,
            onCameraMoveStarted: (reason) {
              // Dragging the map yourself stops following the train.
              if (reason == CameraMoveReason.gesture && _follow) {
                setState(() => _follow = false);
              }
            },
            compassEnabled: false,
            trackCameraPosition: true,
            tiltGesturesEnabled: true,
            rotateGesturesEnabled: true,
            minMaxZoomPreference: const MinMaxZoomPreference(6, 18),
            attributionButtonPosition: AttributionButtonPosition.bottomLeft,
            attributionButtonMargins: math.Point(12, bottomInset),
            foregroundLoadColor: ns.ground,
          ),

          // Top bar: title, count, 2D/3D, filters.
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (widget.standalone) ...[
                        _RoundButton(
                          icon: Icons.arrow_back_rounded,
                          label: 'Back',
                          onTap: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: _Glass(
                          child: Row(
                            children: [
                              const LivePulse(size: 7),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _live.lastPollOk == null
                                      ? 'Finding trains…'
                                      : '$moving trains on the move',
                                  style: AppTheme.body(
                                    context,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _DimensionToggle(is3d: _is3d, onTap: _toggle3d),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (lineKeys.length > 1)
                    SizedBox(
                      height: 38,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          NsChip(
                            label: 'All lines',
                            selected: _lineFilter == null,
                            onTap: () => _setFilter(null),
                          ),
                          for (final e in lineKeys.entries) ...[
                            const SizedBox(width: 8),
                            NsChip(
                              label: e.key,
                              dot: Color(e.value),
                              selected: _lineFilter == e.key,
                              onTap: () => _setFilter(
                                _lineFilter == e.key ? null : e.key,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_live.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _Glass(
                        child: Row(
                          children: [
                            Icon(
                              Icons.wifi_off_rounded,
                              size: 18,
                              color: ns.signal,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _live.error!,
                                style: AppTheme.body(context, size: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Selected train sheet.
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomInset,
            child: AnimatedSwitcher(
              duration: Motion.of(context, Motion.normal),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.25),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(parent: a, curve: Motion.curve)),
                  child: c,
                ),
              ),
              child: selected == null
                  ? const SizedBox.shrink(key: ValueKey('none'))
                  : _TrainSheet(
                      key: ValueKey(selected.tripId),
                      view: selected,
                      following: _follow,
                      onFollow: () => setState(() {
                        _follow = !_follow;
                        _lastFollowMove = DateTime.fromMillisecondsSinceEpoch(
                          0,
                        );
                        _focusedOnce = true;
                      }),
                      onClose: () => setState(() {
                        _selected = null;
                        _follow = false;
                      }),
                      onTrack: () => Navigator.pushNamed(
                        context,
                        '/trip_tracker',
                        arguments: {
                          'tripId': selected.tripId,
                          'gtfsRouteId': selected.vehicle.routeId,
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// White chevron used as the train's direction arrow. It is drawn above the
/// centre so that, rotated with the train, it points ahead of the dot.
Future<Uint8List> _arrowPng() async {
  const size = 64.0;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final paint = Paint()
    ..color = Colors.white
    ..isAntiAlias = true;
  final path = Path()
    ..moveTo(size / 2, 2)
    ..lineTo(size / 2 + 11, 18)
    ..lineTo(size / 2, 13)
    ..lineTo(size / 2 - 11, 18)
    ..close();
  canvas.drawPath(path, paint);
  final img = await rec.endRecording().toImage(size.toInt(), size.toInt());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

class _Glass extends StatelessWidget {
  final Widget child;
  const _Glass({required this.child});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: ns.surface.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ns.border),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: ns.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ns.border),
        ),
        child: Icon(icon, color: ns.text),
      ),
    );
  }
}

class _DimensionToggle extends StatelessWidget {
  final bool is3d;
  final VoidCallback onTap;
  const _DimensionToggle({required this.is3d, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    Widget seg(String t, bool on) => AnimatedContainer(
      duration: Motion.of(context, Motion.fast),
      width: 40,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? ns.signal : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        t,
        style: AppTheme.display(
          context,
          size: 14,
          color: on ? ns.onSignal : ns.muted,
        ),
      ),
    );
    return Pressable(
      onTap: onTap,
      semanticLabel: is3d ? 'Switch to flat map' : 'Switch to 3D map',
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: ns.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ns.border),
        ),
        child: Row(children: [seg('2D', !is3d), seg('3D', is3d)]),
      ),
    );
  }
}

class _TrainSheet extends StatelessWidget {
  final TrainView view;
  final bool following;
  final VoidCallback onFollow;
  final VoidCallback onClose;
  final VoidCallback onTrack;

  const _TrainSheet({
    super.key,
    required this.view,
    required this.following,
    required this.onFollow,
    required this.onClose,
    required this.onTrack,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final line = view.line;
    final color = line != null ? Color(line.color) : LineColors.fallback;
    final stops = view.stops;
    final speed = view.speedKmh;
    final where = stops.at != null
        ? 'At ${titleCase(stops.at!.name)}'
        : stops.next != null
        ? 'Next: ${titleCase(stops.next!.name)}'
        : 'Between stations';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: ns.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.45 : 0.12),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LineDot(color: color),
              const SizedBox(width: 10),
              Text(
                'Train ${view.trainNumber}',
                style: AppTheme.display(context, size: 20),
              ),
              const SizedBox(width: 10),
              const LiveBadge(),
              const Spacer(),
              IconButton(
                tooltip: 'Close',
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, color: ns.muted),
              ),
            ],
          ),
          if (line != null)
            Text(
              routeLabel(line.name),
              style: AppTheme.body(context, size: 13, color: ns.muted),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.place_rounded, size: 16, color: ns.signal),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  where,
                  style: AppTheme.body(context, weight: FontWeight.w700),
                ),
              ),
              if (speed != null)
                Text(
                  speed < 3 ? 'Standing' : '${speed.round()} km/h',
                  style: AppTheme.display(context, size: 15, color: ns.muted),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SignalButton(
                  label: 'Track this train',
                  icon: Icons.near_me_rounded,
                  onPressed: onTrack,
                ),
              ),
              const SizedBox(width: 10),
              Pressable(
                onTap: onFollow,
                semanticLabel: following ? 'Stop following' : 'Follow on map',
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.fast),
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: following
                        ? ns.live.withValues(alpha: 0.16)
                        : ns.surface2,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: following ? ns.live : ns.borderStrong,
                    ),
                  ),
                  child: Icon(
                    following
                        ? Icons.my_location_rounded
                        : Icons.location_searching_rounded,
                    color: following ? ns.live : ns.text,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
