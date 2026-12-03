import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/config/ai_config.dart';
import '../../../core/config/app_constants.dart';
import '../application/arrival_estimate_controller.dart';
import '../application/bus_stop_controller.dart';
import '../application/live_tracking_controller.dart';
import '../application/trip_planner_controller.dart';
import '../application/user_location_controller.dart';
import '../data/bus_stop_repository.dart';
import '../data/destination_search_repository.dart';
import '../data/gemini_client.dart';
import '../data/itinerary_repository.dart';
import '../data/place_interpreter.dart';
import '../data/trip_advisor.dart';
import '../domain/trip_recommendation.dart';
import 'widgets/animated_bus_layer.dart';
import 'widgets/live_map_widgets.dart';

class LiveMapPage extends StatefulWidget {
  const LiveMapPage({
    super.key,
    required this.tracking,
    required this.userLocation,
    required this.stops,
  });

  final LiveTrackingController tracking;
  final UserLocationController userLocation;
  final BusStopController stops;

  @override
  LiveMapPageState createState() => LiveMapPageState();
}

class LiveMapPageState extends State<LiveMapPage> {
  final _mapController = MapController();
  final _itineraryRepository = AssetItineraryRepository();
  late final ArrivalEstimateController _arrivals;
  late final TripPlannerController _tripPlanner;
  final GeminiClient? _gemini = AiConfig.isEnabled
      ? GeminiClient(apiKey: AiConfig.apiKey)
      : null;

  /// The line whose trip the camera last framed.
  String? _focusedTripLine;

  @override
  void initState() {
    super.initState();
    _arrivals = ArrivalEstimateController(repository: _itineraryRepository);
    _tripPlanner = TripPlannerController(
      destinationRepository: NominatimDestinationSearchRepository(),
      stopRepository: const AssetBusStopRepository(),
      itineraryRepository: _itineraryRepository,
      placeInterpreter: _gemini == null
          ? const NoOpPlaceInterpreter()
          : GeminiPlaceInterpreter(_gemini),
      tripAdvisor: _gemini == null
          ? const NoOpTripAdvisor()
          : GeminiTripAdvisor(_gemini),
    );
    widget.tracking.addListener(_onTrackingChanged);
    widget.stops.addListener(_onStopsChanged);
    _arrivals.addListener(_onArrivalsChanged);
    _tripPlanner.addListener(_onTripPlanChanged);
    widget.userLocation.addListener(_onLocationChanged);
    unawaited(_arrivals.load());
    unawaited(_tripPlanner.load());
  }

  @override
  void dispose() {
    widget.tracking.removeListener(_onTrackingChanged);
    widget.stops.removeListener(_onStopsChanged);
    _arrivals
      ..removeListener(_onArrivalsChanged)
      ..dispose();
    _tripPlanner
      ..removeListener(_onTripPlanChanged)
      ..dispose();
    widget.userLocation.removeListener(_onLocationChanged);
    _mapController.dispose();
    _gemini?.dispose();
    super.dispose();
  }

  void _onTrackingChanged() {
    final activeBuses = <String, int>{};
    for (final vehicle in widget.tracking.vehicles) {
      activeBuses[vehicle.line] = (activeBuses[vehicle.line] ?? 0) + 1;
    }
    _tripPlanner.updateActiveBuses(activeBuses);
    _syncArrivalEstimate();
    if (!mounted) return;
    setState(() {});
  }

  void _onLocationChanged() {
    _tripPlanner.updateOrigin(widget.userLocation.location);
    if (mounted) setState(() {});
  }

  void _onStopsChanged() {
    _syncArrivalEstimate();
    if (mounted) setState(() {});
  }

  void _onArrivalsChanged() {
    if (mounted) setState(() {});
  }

  void _onTripPlanChanged() {
    final recommendation = _tripPlanner.bestRecommendation;
    if (recommendation != null &&
        recommendation.line != widget.tracking.selectedLine) {
      widget.tracking.selectLine(recommendation.line, allowUnavailable: true);
    }
    // Reframe only when Gemini's advice swapped the line the camera shows;
    // location updates never move the camera.
    if (_tripPlanner.takeAdviceReorder() &&
        recommendation != null &&
        _focusedTripLine != null &&
        recommendation.line != _focusedTripLine &&
        mounted) {
      _focusTripRecommendation(recommendation);
    }
    _syncArrivalEstimate();
    if (mounted) setState(() {});
  }

  void _syncArrivalEstimate() {
    _arrivals.updateInputs(
      selectedLine: widget.tracking.selectedLine,
      vehicles: widget.tracking.visibleVehicles,
      targetStop:
          _tripPlanner.bestRecommendation?.boardingStop ??
          widget.stops.recommendedStop,
    );
  }

  Future<void> _locateUser() async {
    final location = await widget.userLocation.locate();
    if (location != null && mounted) _mapController.move(location, 15.5);
  }

  void _focusVisibleVehicles() {
    final vehicles = widget.tracking.visibleVehicles;
    if (vehicles.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (vehicles.length == 1) {
        _mapController.move(vehicles.single.location, 14.5);
        return;
      }
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(
            vehicles.map((vehicle) => vehicle.location).toList(),
          ),
          padding: const EdgeInsets.fromLTRB(44, 150, 44, 250),
          maxZoom: 14.5,
        ),
      );
    });
  }

  /// Called by the shell after a line is selected in another tab.
  void focusSelectedLine() => _focusVisibleVehicles();

  Future<void> _searchDestination(String query) async {
    await _tripPlanner.search(query);
    final recommendation = _tripPlanner.bestRecommendation;
    if (recommendation == null || !mounted) return;
    _focusTripRecommendation(recommendation);
  }

  void _focusTripRecommendation(TripRecommendation recommendation) {
    _focusedTripLine = recommendation.line;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([
          if (widget.userLocation.location != null)
            widget.userLocation.location!,
          recommendation.boardingStop.stop.location,
          recommendation.destination.location,
        ]),
        padding: const EdgeInsets.fromLTRB(48, 190, 48, 280),
        maxZoom: 15,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = widget.tracking.visibleVehicles;
    final userLocation = widget.userLocation.location;
    final selectedLine = widget.tracking.selectedLine;
    final tripRecommendation = _tripPlanner.bestRecommendation;
    final recommendedStop =
        tripRecommendation?.boardingStop ?? widget.stops.recommendedStop;
    final stopMarkers = [
      ...widget.stops.selectedLineStops
          .where((stop) => stop != recommendedStop?.stop)
          .map(
            (stop) => Marker(
              point: stop.location,
              width: 34,
              height: 34,
              child: BusStopMarker(stop: stop, selectedLine: selectedLine),
            ),
          ),
      if (recommendedStop != null)
        Marker(
          point: recommendedStop.stop.location,
          width: 48,
          height: 48,
          child: BusStopMarker(
            stop: recommendedStop.stop,
            isRecommended: true,
            selectedLine: selectedLine,
            distanceMeters: recommendedStop.distanceMeters,
          ),
        ),
    ];
    final animationDuration = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 420);
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: LatLng(
                AppConstants.defaultLatitude,
                AppConstants.defaultLongitude,
              ),
              initialZoom: AppConstants.defaultMapZoom,
              interactionOptions: InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.eob',
              ),
              MarkerLayer(
                markers: [
                  ...stopMarkers,
                  if (userLocation != null)
                    Marker(
                      point: userLocation,
                      width: 42,
                      height: 42,
                      child: const UserLocationMarker(),
                    ),
                  if (_tripPlanner.destination != null)
                    Marker(
                      point: _tripPlanner.destination!.location,
                      width: 46,
                      height: 46,
                      child: const DestinationMarker(),
                    ),
                ],
              ),
              AnimatedBusLayer(vehicles: vehicles),
              // Code developed by Miguel Valadão. All rights reserved.
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: MapHeader(
                count: vehicles.length,
                updating: widget.tracking.isLoading,
                updatedAt: widget.tracking.updatedAt,
                onRefresh: widget.tracking.isLoading
                    ? null
                    : () => widget.tracking.refresh(),
              ),
            ),
          ),
          Positioned(
            top: 88,
            left: 16,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: TripPlannerPanel(
                isSearching: _tripPlanner.isSearching,
                destination: _tripPlanner.destination,
                destinationMatches: _tripPlanner.destinationMatches,
                recommendation: tripRecommendation,
                errorMessage: _tripPlanner.errorMessage,
                advice: _tripPlanner.advice,
                isAdvising: _tripPlanner.isAdvising,
                onSearch: _searchDestination,
                onDestinationSelected: (destination) {
                  _tripPlanner.selectDestination(destination);
                  final recommendation = _tripPlanner.bestRecommendation;
                  if (recommendation != null) {
                    _focusTripRecommendation(recommendation);
                  }
                },
              ),
            ),
          ),
          AnimatedPositioned(
            duration: animationDuration,
            curve: Curves.easeOutCubic,
            right: 18,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: LocationButton(
                isLocating: widget.userLocation.isLocating,
                hasLocation: userLocation != null,
                onPressed: widget.userLocation.isLocating ? null : _locateUser,
              ),
            ),
          ),
          if (widget.tracking.isLoading && !widget.tracking.hasVehicles)
            const Center(child: CircularProgressIndicator())
          else if (!widget.tracking.hasVehicles)
            ConnectionErrorCard(
              onRetry: () => widget.tracking.refresh(),
              message:
                  widget.tracking.errorMessage ?? 'Nenhuma posição disponível.',
            ),
        ],
      ),
    );
  }
}
