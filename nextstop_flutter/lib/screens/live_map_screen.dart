import 'dart:async';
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
  final Set<String> _trainIcons = {}; // train images added to the style
  int _flowStep = 0;
  bool _flowBusy = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _selected = widget.focusTripId;
    _follow = widget.focusTripId != null;
    _ticker = FrameTicker(this, (_) {
      _pushTrains();
      _stepFlow();
    }, every: const Duration(milliseconds: 120));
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
    _search.dispose();
    _searchFocus.dispose();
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

    _trainIcons.clear();
    try {
      // Rounded cards that MapLibre stretches behind labels.
      await map.addImage(
        'ns-card-dark',
        await _cardPng(
          fill: const Color(0xE00D1322),
          stroke: const Color(0xFF2B3654),
        ),
        false,
        3,
      );
      await map.addImage(
        'ns-card-light',
        await _cardPng(
          fill: const Color(0xF2FFFFFF),
          stroke: const Color(0xFFCFD6E3),
        ),
        false,
        3,
      );
      await map.addImage(
        'ns-card-train',
        await _cardPng(
          fill: const Color(0xFFF2F4F8),
          stroke: const Color(0xFFF2F4F8),
          radius: 14,
        ),
        false,
        3,
      );
    } catch (e) {
      debugPrint('Card images failed: $e');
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
    // A soft ring under every train; the selected one pulses in mint.
    await map.addCircleLayer(
      'ns-trains',
      'ns-train-halo',
      CircleLayerProperties(
        circleColor: [
          'case',
          ['get', 'selected'],
          LineColors.toHex(ns.live),
          ['get', 'color'],
        ],
        circleOpacity: [
          'case',
          ['get', 'dim'],
          0.0,
          ['get', 'selected'],
          ['get', 'pulseO'],
          0.22,
        ],
        circleRadius: [
          'case',
          ['get', 'selected'],
          ['get', 'pulseR'],
          11,
        ],
        circlePitchAlignment: 'map',
      ),
      enableInteraction: false,
    );
    // The train itself, drawn in its line's colour and turned to its heading.
    await map.addSymbolLayer(
      'ns-trains',
      'ns-train-icon',
      SymbolLayerProperties(
        iconImage: ['get', 'icon'],
        iconRotate: ['get', 'bearing'],
        iconRotationAlignment: 'map',
        iconPitchAlignment: 'map',
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        iconSize: [
          'case',
          ['get', 'selected'],
          1.35,
          1.0,
        ],
        iconOpacity: [
          'case',
          ['get', 'dim'],
          0.2,
          1.0,
        ],
      ),
    );
    // Train numbers on the others, once zoomed in.
    await map.addSymbolLayer(
      'ns-trains',
      'ns-train-label',
      SymbolLayerProperties(
        textField: ['get', 'label'],
        textFont: ['Noto Sans Bold'],
        textSize: 11,
        textOffset: [0, -1.9],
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
      minzoom: 11.5,
      filter: [
        '!',
        ['get', 'selected'],
      ],
    );
    // The floating card over the selected train: number and speed.
    await map.addSymbolLayer(
      'ns-trains',
      'ns-train-card',
      SymbolLayerProperties(
        textField: ['get', 'card'],
        textFont: ['Noto Sans Bold'],
        textSize: 13,
        textColor: '#0A0F1C',
        textAnchor: 'bottom',
        textOffset: [0, -2.2],
        iconImage: 'ns-card-train',
        iconTextFit: 'both',
        iconTextFitPadding: [7, 12, 7, 12],
        textAllowOverlap: true,
        textIgnorePlacement: true,
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
      ),
      filter: ['get', 'selected'],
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
      // Small dashes that run along the lines.
      await map.addLineLayer(
        'ns-routes',
        'ns-route-flow',
        LineLayerProperties(
          lineColor: '#FFFFFF',
          lineWidth: [
            'interpolate',
            ['linear'],
            ['zoom'],
            9,
            1,
            15,
            2.5,
          ],
          lineOpacity: [
            'case',
            ['get', 'dim'],
            0.0,
            dark ? 0.55 : 0.8,
          ],
          lineDasharray: _flowDash(0),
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
          textSize: 11.5,
          textAnchor: 'bottom',
          textOffset: [0, -1.1],
          textColor: dark ? '#C9D0DD' : '#2A3346',
          iconImage: dark ? 'ns-card-dark' : 'ns-card-light',
          iconTextFit: 'both',
          iconTextFitPadding: [4, 8, 4, 8],
          textOpacity: [
            'case',
            ['get', 'dim'],
            0.0,
            1.0,
          ],
          iconOpacity: [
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
      final reduced = Motion.reduced(context);
      final phase = (now.millisecondsSinceEpoch % 2000) / 2000;
      for (var i = 0; i < views.length; i++) {
        final v = views[i];
        if (v.lat == 0 && v.lon == 0) continue;
        final color = v.line != null
            ? _hex(v.line!.color)
            : LineColors.toHex(LineColors.fallback);
        final icon = 'ns-train-${color.replaceAll('#', '').toLowerCase()}';
        if (!_trainIcons.contains(icon)) {
          _trainIcons.add(icon);
          await map.addImage(icon, await _trainPng(_parseHex(color)), false, 3);
        }
        final speed = v.speedKmh;
        features.add({
          'type': 'Feature',
          // The trip id, so a tap on the train hands it straight back.
          'id': v.tripId,
          'properties': {
            'tripId': v.tripId,
            'label': v.trainNumber,
            'card': speed == null
                ? v.trainNumber
                : speed < 3
                ? '${v.trainNumber} · standing'
                : '${v.trainNumber} · ${speed.round()} km/h',
            'icon': icon,
            'pulseR': reduced ? 18 : 12 + 20 * phase,
            'pulseO': reduced ? 0.25 : 0.5 * (1 - phase),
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
    const trainLayers = {'ns-train-icon', 'ns-train-label', 'ns-train-card'};
    if (!trainLayers.contains(layerId)) return;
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

  /// Dash pattern for one step of the moving dashes: a short dash that
  /// moves one unit along a twelve-unit gap each step.
  static List<double> _flowDash(int step) => [
    0,
    step.toDouble(),
    1,
    11.0 - step,
  ];

  Future<void> _stepFlow() async {
    final map = _map;
    if (map == null || !_staticAdded || _flowBusy || !widget.active) return;
    if (Motion.reduced(context)) return;
    _flowBusy = true;
    _flowStep = (_flowStep + 1) % 12;
    try {
      await map.setLayerProperties(
        'ns-route-flow',
        LineLayerProperties(lineDasharray: _flowDash(_flowStep)),
      );
    } catch (_) {
    } finally {
      _flowBusy = false;
    }
  }

  // ---------------------------------------------------------------- search

  List<_SearchHit> _hits(List<TrainView> views) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final hits = <_SearchHit>[];
    for (final v in views) {
      if (v.trainNumber.toLowerCase().contains(q)) {
        final to = v.towards;
        hits.add(
          _SearchHit(
            title: 'Train ${v.trainNumber}',
            subtitle: to != null
                ? 'To ${titleCase(to.name)}'
                : (v.line != null ? routeLabel(v.line!.name) : 'Running now'),
            tripId: v.tripId,
            color: v.line != null ? Color(v.line!.color) : LineColors.fallback,
          ),
        );
      }
    }
    final seen = <String>{};
    for (final l in _live.lines) {
      for (final st in l.shape.stations) {
        final name = titleCase(st.name);
        if (!name.toLowerCase().contains(q) || !seen.add(name)) continue;
        hits.add(
          _SearchHit(
            title: name,
            subtitle: routeLabel(l.name),
            at: LatLng(st.lat, st.lon),
            color: Color(l.color),
          ),
        );
      }
    }
    return hits.take(6).toList();
  }

  Future<void> _openHit(_SearchHit hit) async {
    _search.clear();
    _searchFocus.unfocus();
    setState(() => _query = '');
    if (hit.tripId != null) {
      await _selectTrain(hit.tripId);
      return;
    }
    final map = _map;
    final at = hit.at;
    if (map == null || at == null) return;
    setState(() => _follow = false);
    try {
      await map.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: at,
            zoom: 15,
            tilt: _is3d ? 55 : 0,
            bearing: map.cameraPosition?.bearing ?? 0,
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
    final running = views.where((v) => !_dimLine(v.line)).length;
    final selected = _selected == null ? null : _live.viewOf(_selected!, now);
    final lineKeys = <String, int>{};
    final lineCounts = <String, int>{};
    for (final l in _live.lines) {
      lineKeys.putIfAbsent(_lineKey(l), () => l.color);
    }
    for (final v in views) {
      if (v.line == null) continue;
      final k = _lineKey(v.line!);
      lineCounts[k] = (lineCounts[k] ?? 0) + 1;
    }
    final hits = _hits(views);
    final bottomInset = widget.standalone
        ? MediaQuery.paddingOf(context).bottom + 12
        : MediaQuery.paddingOf(context).bottom + 88;

    return Scaffold(
      backgroundColor: ns.ground,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          MapLibreMap(
            styleString: style,
            initialCameraPosition: const CameraPosition(
              target: _klSentral,
              zoom: 11.3,
              tilt: 52,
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
            attributionButtonPosition: AttributionButtonPosition.topRight,
            attributionButtonMargins: const math.Point(12, 200),
            foregroundLoadColor: ns.ground,
          ),

          // Fade the top of the map so the controls read well.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 230,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.38, 1],
                    colors: [
                      ns.ground,
                      ns.ground.withValues(alpha: 0.92),
                      ns.ground.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Top: search, line filters, 2D/3D.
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
                        child: _SearchField(
                          controller: _search,
                          focusNode: _searchFocus,
                          onChanged: (v) => setState(() => _query = v),
                          onClear: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_query.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _SearchResults(hits: hits, onTap: _openHit),
                    )
                  else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 38,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          NsChip(
                            label: 'All · ${views.length}',
                            selected: _lineFilter == null,
                            onTap: () => _setFilter(null),
                          ),
                          for (final e in lineKeys.entries) ...[
                            const SizedBox(width: 8),
                            NsChip(
                              label: lineCounts[e.key] == null
                                  ? e.key
                                  : '${e.key} · ${lineCounts[e.key]}',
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
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _DimensionToggle(is3d: _is3d, onTap: _toggle3d),
                    ),
                  ],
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

          // Bottom sheet: what's running, and the selected train.
          Positioned(
            left: 12,
            right: 12,
            bottom: bottomInset,
            child: _MapSheet(
              live: _live,
              running: running,
              view: selected,
              following: _follow,
              onFollow: () => setState(() {
                _follow = !_follow;
                _lastFollowMove = DateTime.fromMillisecondsSinceEpoch(0);
                _focusedOnce = true;
              }),
              onClose: () => setState(() {
                _selected = null;
                _follow = false;
              }),
              onTrack: selected == null
                  ? null
                  : () => Navigator.pushNamed(
                      context,
                      '/trip_tracker',
                      arguments: {
                        'tripId': selected.tripId,
                        'gtfsRouteId': selected.vehicle.routeId,
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ images

Future<Uint8List> _png(int w, int h, void Function(Canvas c) draw) async {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec));
  final img = await rec.endRecording().toImage(w, h);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}

/// A rounded card, drawn at 3x, that MapLibre stretches behind a label.
Future<Uint8List> _cardPng({
  required Color fill,
  required Color stroke,
  double radius = 10,
}) {
  const scale = 3.0;
  const w = 120.0, h = 34.0;
  return _png((w * scale).toInt(), (h * scale).toInt(), (c) {
    c.scale(scale);
    final r = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0.75, 0.75, w - 1.5, h - 1.5),
      Radius.circular(radius),
    );
    c.drawRRect(r, Paint()..color = fill);
    c.drawRRect(
      r,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  });
}

/// A small train seen from above, nose up, with a stripe in its line colour.
/// MapLibre turns it to the train's heading.
Future<Uint8List> _trainPng(Color line) {
  const scale = 3.0;
  const w = 14.0, h = 32.0;
  return _png((w * scale).toInt(), (h * scale).toInt(), (c) {
    c.scale(scale);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(1, 1, w - 2, h - 2),
      const Radius.circular(6),
    );
    c.drawRRect(body, Paint()..color = const Color(0xFFEEF3FF));
    c.drawRRect(
      body,
      Paint()
        ..color = const Color(0x990A0F1C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(w / 2 - 2.2, 8, 4.4, h - 12),
        const Radius.circular(2.2),
      ),
      Paint()..color = line,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(3, 2.5, w - 6, 4.5),
        const Radius.circular(2.2),
      ),
      Paint()..color = const Color(0xFFFFE2A8),
    );
  });
}

Color _parseHex(String hex) {
  final v = int.tryParse(hex.replaceAll('#', ''), radix: 16) ?? 0x4C8DFF;
  return Color(0xFF000000 | v);
}

// ------------------------------------------------------------------ widgets

class _SearchHit {
  final String title;
  final String subtitle;
  final String? tripId;
  final LatLng? at;
  final Color color;
  const _SearchHit({
    required this.title,
    required this.subtitle,
    required this.color,
    this.tripId,
    this.at,
  });
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Container(
      height: 50,
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: BoxDecoration(
        color: ns.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ns.borderStrong),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: ns.muted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: AppTheme.body(context, size: 15, weight: FontWeight.w500),
              cursorColor: ns.signal,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: 'Find a train or station',
                hintStyle: AppTheme.body(context, size: 15, color: ns.muted),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              onPressed: onClear,
              icon: Icon(Icons.close_rounded, size: 20, color: ns.muted),
            ),
        ],
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  final List<_SearchHit> hits;
  final ValueChanged<_SearchHit> onTap;
  const _SearchResults({required this.hits, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    return Container(
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ns.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: hits.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No running train or station matches that.',
                style: AppTheme.body(context, size: 14, color: ns.muted),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < hits.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: ns.surface2),
                  Pressable(
                    onTap: () => onTap(hits[i]),
                    semanticLabel: '${hits[i].title}, ${hits[i].subtitle}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            hits[i].tripId != null
                                ? Icons.train_rounded
                                : Icons.place_rounded,
                            size: 20,
                            color: hits[i].color,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  hits[i].title,
                                  style: AppTheme.body(
                                    context,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  hits[i].subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.body(
                                    context,
                                    size: 12,
                                    color: ns.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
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
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: ns.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: ns.borderStrong),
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
      width: 44,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? ns.signal : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        t,
        style: AppTheme.display(
          context,
          size: 13,
          color: on ? ns.onSignal : ns.muted,
        ),
      ),
    );
    return Pressable(
      onTap: onTap,
      semanticLabel: is3d ? 'Switch to flat map' : 'Switch to 3D map',
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: ns.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: ns.borderStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            seg('2D', !is3d),
            const SizedBox(width: 2),
            seg('3D', is3d),
          ],
        ),
      ),
    );
  }
}

/// The sheet at the bottom of the map. It always says how many trains are
/// running and how fresh the data is; with a train picked it shows where
/// that train is going and lets you follow it.
class _MapSheet extends StatefulWidget {
  final LiveTrains live;
  final int running;
  final TrainView? view;
  final bool following;
  final VoidCallback onFollow;
  final VoidCallback onClose;
  final VoidCallback? onTrack;

  const _MapSheet({
    required this.live,
    required this.running,
    required this.view,
    required this.following,
    required this.onFollow,
    required this.onClose,
    required this.onTrack,
  });

  @override
  State<_MapSheet> createState() => _MapSheetState();
}

class _MapSheetState extends State<_MapSheet> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Keeps "Updated … ago" current between polls.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _updated() {
    final t = widget.live.lastFeedTime ?? widget.live.lastPollOk;
    if (t == null) return 'Connecting…';
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 0 || s < 5) return 'Updated just now';
    if (s < 60) return 'Updated $s s ago';
    final m = s ~/ 60;
    return 'Updated $m min ago';
  }

  @override
  Widget build(BuildContext context) {
    final ns = context.ns;
    final view = widget.view;
    final status = widget.live.lastPollOk == null
        ? 'Finding trains…'
        : widget.running == 1
        ? '1 train running'
        : '${widget.running} trains running';

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
      decoration: BoxDecoration(
        color: ns.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: ns.borderStrong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.5 : 0.12),
            blurRadius: 40,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: AnimatedSize(
        duration: Motion.of(context, Motion.normal),
        curve: Motion.curve,
        alignment: Alignment.bottomCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: ns.borderStrong,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const LivePulse(size: 6),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    status,
                    style: AppTheme.body(context, size: 13, color: ns.muted),
                  ),
                ),
                Text(
                  _updated(),
                  style: AppTheme.body(context, size: 13, color: ns.muted),
                ),
              ],
            ),
            if (view == null) ...[
              const SizedBox(height: 10),
              Text(
                'Tap a train to see where it’s heading.',
                style: AppTheme.body(
                  context,
                  size: 15,
                  weight: FontWeight.w600,
                ),
              ),
            ] else
              _selectedBody(context, view),
          ],
        ),
      ),
    );
  }

  Widget _selectedBody(BuildContext context, TrainView view) {
    final ns = context.ns;
    final line = view.line;
    final color = line != null ? Color(line.color) : LineColors.fallback;
    final stops = view.stops;
    final speed = view.speedKmh;
    final eta = view.minutesToNext;
    final where = stops.at != null
        ? 'At ${titleCase(stops.at!.name)}'
        : stops.next != null
        ? 'Next: ${titleCase(stops.next!.name)}'
              '${eta != null ? ' in about $eta min' : ''}'
        : 'Between stations';
    final to = view.towards;

    return Column(
      key: ValueKey(view.tripId),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 52,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(16),
              ),
              child: FittedBox(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    view.trainNumber,
                    style: AppTheme.display(
                      context,
                      size: 14,
                      color: Color.lerp(color, Colors.white, 0.35),
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    to != null
                        ? 'To ${titleCase(to.name)}'
                        : 'Train ${view.trainNumber}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(context, size: 18),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    where,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.body(context, size: 14, color: ns.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              speed == null
                  ? ''
                  : speed < 3
                  ? 'Standing'
                  : '${speed.round()} km/h',
              style: AppTheme.body(context, size: 13, color: ns.muted),
            ),
            IconButton(
              tooltip: 'Close',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onClose,
              icon: Icon(Icons.close_rounded, size: 20, color: ns.muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SignalButton(
                label: widget.following
                    ? 'Following this train'
                    : 'Follow this train',
                icon: widget.following
                    ? Icons.my_location_rounded
                    : Icons.near_me_rounded,
                onPressed: widget.onFollow,
              ),
            ),
            const SizedBox(width: 10),
            Pressable(
              onTap: widget.onTrack,
              semanticLabel: 'See this train’s stops',
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: ns.surface2,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ns.borderStrong),
                ),
                child: Icon(Icons.format_list_bulleted_rounded, color: ns.text),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
