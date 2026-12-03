import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../application/arrival_estimate_controller.dart';
import '../../domain/bus_stop.dart';
import '../../domain/bus_position.dart';
import '../../domain/destination.dart';
import '../../domain/trip_advice.dart';
import '../../domain/trip_recommendation.dart';

class MapHeader extends StatelessWidget {
  const MapHeader({
    super.key,
    required this.count,
    required this.updating,
    required this.updatedAt,
    required this.onRefresh,
  });

  final int count;
  final bool updating;
  final DateTime? updatedAt;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final stamp = updatedAt == null
        ? 'Conectando…'
        : 'Atualizado às ${TimeOfDay.fromDateTime(updatedAt!).format(context)}';
    return Row(
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: cardDecoration(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.directions_bus_rounded,
                    color: Color(0xFF008D6B),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'E o Balaio?',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '$count veículos • $stamp',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF55716A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Material(
          color: const Color(0xFF004F40),
          borderRadius: BorderRadius.circular(16),
          child: IconButton(
            onPressed: onRefresh,
            tooltip: 'Atualizar agora',
            icon: updating
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

class LinePanel extends StatelessWidget {
  const LinePanel({
    super.key,
    required this.lines,
    required this.selectedLine,
    required this.lineQuery,
    required this.vehicles,
    required this.errorMessage,
    required this.locationMessage,
    required this.nearbyCount,
    required this.nearestDistanceMeters,
    required this.lineStopCount,
    required this.recommendedStopDistanceMeters,
    required this.arrivalEstimate,
    required this.tripRecommendation,
    required this.onLineSelected,
    required this.onLineQueryChanged,
    required this.onLineSubmitted,
    required this.onCollapse,
  });

  final List<String> lines;
  final String? selectedLine;
  final String lineQuery;
  final List<BusPosition> vehicles;
  final String? errorMessage;
  final String? locationMessage;
  final int? nearbyCount;
  final double? nearestDistanceMeters;
  final int? lineStopCount;
  final double? recommendedStopDistanceMeters;
  final ArrivalEstimate? arrivalEstimate;
  final TripRecommendation? tripRecommendation;
  final ValueChanged<String> onLineSelected;
  final ValueChanged<String> onLineQueryChanged;
  final VoidCallback onLineSubmitted;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final destination = vehicles.firstOrNull?.destination;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: cardDecoration(26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Qual linha você quer acompanhar?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                onPressed: onCollapse,
                tooltip: 'Recolher busca de linhas',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                color: const Color(0xFF006F58),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LineSearchField(
            query: lineQuery,
            onChanged: onLineQueryChanged,
            onSubmitted: onLineSubmitted,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 42,
            child: lines.isEmpty
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Nenhuma linha encontrada.'),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: lines.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, index) {
                      final line = lines[index];
                      final isActive = line == selectedLine;
                      return ChoiceChip(
                        label: Text(line),
                        selected: isActive,
                        onSelected: (_) => onLineSelected(line),
                        selectedColor: const Color(0xFFB8F5D7),
                        side: BorderSide(
                          color: isActive
                              ? Colors.transparent
                              : const Color(0xFFD2DFDB),
                        ),
                        labelStyle: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: isActive
                              ? const Color(0xFF004B39)
                              : const Color(0xFF38514D),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.circle, size: 10, color: Color(0xFF00A87A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${vehicles.length} ônibus em operação${destination == null ? '' : ' • $destination'}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF3D5651),
                  ),
                ),
              ),
            ],
          ),
          if (nearbyCount != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.near_me_rounded,
                  size: 15,
                  color: Color(0xFF006F58),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$nearbyCount ônibus a até 1,5 km${nearestDistanceMeters == null ? '' : ' • mais próximo a ${_distanceLabel(nearestDistanceMeters!)}'}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF3D5651),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (lineStopCount != null && selectedLine != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.directions_bus_rounded,
                  size: 15,
                  color: Color(0xFF008D6B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$lineStopCount pontos da linha $selectedLine',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF3D5651),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (recommendedStopDistanceMeters != null &&
              selectedLine != null) ...[
            const SizedBox(height: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3CC),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 17,
                      color: Color(0xFF9A6500),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Ponto recomendado para a linha $selectedLine • ${_distanceLabel(recommendedStopDistanceMeters!)}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6F4A00),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (tripRecommendation != null) ...[
            const SizedBox(height: 8),
            Text(
              'Desça a ${_distanceLabel(tripRecommendation!.walkFromAlightingMeters)} do destino.',
              style: const TextStyle(fontSize: 12, color: Color(0xFF3D5651)),
            ),
          ],
          if (arrivalEstimate != null) ...[
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFDDF5EE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.schedule_rounded,
                      size: 17,
                      color: Color(0xFF006F58),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Próximo ônibus em ~${arrivalEstimate!.estimatedMinutes} min • ${_distanceLabel(arrivalEstimate!.remainingMeters)} pela rota (15 km/h)',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF00513F),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              errorMessage!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFAF3A35)),
            ),
          ],
          if (locationMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              locationMessage!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFAF3A35)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Gemini's reason for the best line and notes on the others, or the static
/// hint when there is no advice.
class _TripAdviceDetails extends StatefulWidget {
  const _TripAdviceDetails({required this.advice, required this.isAdvising});

  final TripAdvice? advice;
  final bool isAdvising;

  @override
  State<_TripAdviceDetails> createState() => _TripAdviceDetailsState();
}

class _TripAdviceDetailsState extends State<_TripAdviceDetails> {
  static const _textStyle = TextStyle(fontSize: 11, color: Color(0xFF3D5651));

  bool _showAlternatives = false;

  @override
  void didUpdateWidget(_TripAdviceDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.advice, widget.advice)) _showAlternatives = false;
  }

  @override
  Widget build(BuildContext context) {
    final advice = widget.advice;
    if (advice == null) {
      return Text(
        widget.isAdvising
            ? 'Analisando as linhas…'
            : 'O ponto marcado está no sentido do destino.',
        style: _textStyle,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          advice.reason,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: _textStyle,
        ),
        if (advice.alternatives.isNotEmpty) ...[
          InkWell(
            onTap: () => setState(() => _showAlternatives = !_showAlternatives),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Outras linhas',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F3B36),
                    ),
                  ),
                  Icon(
                    _showAlternatives
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: const Color(0xFF1F3B36),
                  ),
                ],
              ),
            ),
          ),
          if (_showAlternatives)
            for (final note in advice.alternatives)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('Linha ${note.line} — ${note.note}', style: _textStyle),
              ),
        ],
      ],
    );
  }
}

class TripPlannerPanel extends StatefulWidget {
  const TripPlannerPanel({
    super.key,
    required this.isSearching,
    required this.destination,
    required this.destinationMatches,
    required this.recommendation,
    required this.errorMessage,
    required this.onSearch,
    required this.onDestinationSelected,
    this.advice,
    this.isAdvising = false,
  });

  final bool isSearching;
  final Destination? destination;
  final List<Destination> destinationMatches;
  final TripRecommendation? recommendation;
  final String? errorMessage;

  /// Gemini's explanation of why [recommendation] is the best line.
  final TripAdvice? advice;
  final bool isAdvising;
  final ValueChanged<String> onSearch;
  final ValueChanged<Destination> onDestinationSelected;

  @override
  State<TripPlannerPanel> createState() => _TripPlannerPanelState();
}

class _TripPlannerPanelState extends State<TripPlannerPanel> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: cardDecoration(16),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: widget.onSearch,
            decoration: InputDecoration(
              hintText: 'Para onde você vai?',
              prefixIcon: const Icon(Icons.place_outlined),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF0F5F2),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: widget.isSearching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: 'Buscar destino',
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: () => widget.onSearch(_controller.text),
                    ),
            ),
          ),
          if (widget.destinationMatches.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('destination-picker'),
                onPressed: _pickDestination,
                icon: const Icon(Icons.location_on_outlined, size: 18),
                label: Text(
                  _shortAddress(
                    widget.destination?.label ??
                        widget.destinationMatches.first.label,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  minimumSize: const Size.fromHeight(48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
              ),
            ),
          ],
          if (widget.recommendation != null) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 17,
                  color: Color(0xFF9A6500),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Melhor opção: linha ${widget.recommendation!.line} • embarque a ${_distanceLabel(widget.recommendation!.walkToBoardingMeters)}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF6F4A00),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            _TripAdviceDetails(advice: widget.advice, isAdvising: widget.isAdvising),
          ],
          if (widget.errorMessage != null) ...[
            const SizedBox(height: 7),
            Text(
              widget.errorMessage!,
              style: const TextStyle(fontSize: 12, color: Color(0xFFAF3A35)),
            ),
          ],
        ],
      ),
    ),
  );

  String _shortAddress(String label) {
    final comma = label.indexOf(',');
    return comma == -1 ? label : label.substring(0, comma);
  }

  Future<void> _pickDestination() async {
    final destination = await showModalBottomSheet<Destination>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: widget.destinationMatches.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final candidate = widget.destinationMatches[index];
            final isSelected = candidate == widget.destination;
            return ListTile(
              leading: Icon(
                isSelected
                    ? Icons.location_on_rounded
                    : Icons.location_on_outlined,
              ),
              title: Text(_shortAddress(candidate.label)),
              subtitle: Text(
                candidate.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              selected: isSelected,
              onTap: () => Navigator.pop(context, candidate),
            );
          },
        ),
      ),
    );
    if (destination != null) widget.onDestinationSelected(destination);
  }
}

class LineSearchField extends StatefulWidget {
  const LineSearchField({
    super.key,
    required this.query,
    required this.onChanged,
    required this.onSubmitted,
  });

  final String query;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  State<LineSearchField> createState() => _LineSearchFieldState();
}

class _LineSearchFieldState extends State<LineSearchField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(covariant LineSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.query,
        selection: TextSelection.collapsed(offset: widget.query.length),
      );
    }
  }

  // Code developed by Miguel Valadão. All rights reserved.
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    onChanged: (value) {
      setState(() {});
      widget.onChanged(value);
    },
    onSubmitted: (_) => widget.onSubmitted(),
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'Digite a linha, ex.: 8551',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: _controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpar busca',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _controller.clear();
                setState(() {});
                widget.onChanged('');
              },
            ),
      filled: true,
      fillColor: const Color(0xFFF0F5F2),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

class BusMarker extends StatelessWidget {
  const BusMarker({super.key, required this.vehicle});

  final BusPosition vehicle;

  @override
  Widget build(BuildContext context) {
    final heading = vehicle.heading ?? 0;
    return Tooltip(
      message:
          'Linha ${vehicle.line}${vehicle.label == null ? '' : ' • ${vehicle.label}'}',
      child: Transform.rotate(
        angle: heading * math.pi / 180,
        child: CustomPaint(
          painter: const _BusDropPainter(),
          child: const SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Icon(
                Icons.directions_bus_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BusDropPainter extends CustomPainter {
  const _BusDropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, 2)
      ..cubicTo(7, 13, 6, 29, 15, 40)
      ..cubicTo(20, 46, 28, 46, 33, 40)
      ..cubicTo(42, 29, 41, 13, size.width / 2, 2)
      ..close();
    canvas.drawShadow(path, const Color(0x50001F18), 5, true);
    canvas.drawPath(path, Paint()..color = const Color(0xFF006F58));
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _BusDropPainter oldDelegate) => false;
}

class UserLocationMarker extends StatelessWidget {
  const UserLocationMarker({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Color(0xFF1976D2),
      shape: BoxShape.circle,
      border: Border.fromBorderSide(BorderSide(color: Colors.white, width: 4)),
      boxShadow: [
        BoxShadow(
          color: Color(0x55000000),
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Icon(Icons.person_pin_circle_rounded, color: Colors.white, size: 23),
  );
}

class DestinationMarker extends StatelessWidget {
  const DestinationMarker({super.key});

  @override
  Widget build(BuildContext context) => const Tooltip(
    message: 'Destino',
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Color(0xFFD64B3C),
        shape: BoxShape.circle,
        border: Border.fromBorderSide(
          BorderSide(color: Colors.white, width: 3),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 7,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Icon(Icons.flag_rounded, color: Colors.white, size: 23),
    ),
  );
}

class BusStopMarker extends StatelessWidget {
  const BusStopMarker({
    super.key,
    required this.stop,
    this.isRecommended = false,
    this.selectedLine,
    this.distanceMeters,
  });

  final BusStop stop;
  final bool isRecommended;
  final String? selectedLine;
  final double? distanceMeters;

  @override
  Widget build(BuildContext context) {
    final color = isRecommended
        ? const Color(0xFFFFB300)
        : const Color(0xFF008D6B);
    final size = isRecommended ? 44.0 : 30.0;
    final lineDescription = selectedLine == null
        ? '${stop.lines.length} linha${stop.lines.length == 1 ? '' : 's'}'
        : isRecommended
        ? 'Ponto recomendado para a linha $selectedLine'
        : 'Atende a linha $selectedLine';
    return Tooltip(
      message:
          '$lineDescription${distanceMeters == null ? '' : ' • ${_distanceLabel(distanceMeters!)}'}',
      child: Center(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white,
              width: isRecommended ? 3 : 2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33001F18),
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Icon(
            isRecommended ? Icons.star_rounded : Icons.directions_bus_rounded,
            size: isRecommended ? 23 : 17,
            color: isRecommended ? const Color(0xFF533800) : Colors.white,
          ),
        ),
      ),
    );
  }
}

class LocationButton extends StatelessWidget {
  const LocationButton({
    super.key,
    required this.isLocating,
    required this.hasLocation,
    required this.onPressed,
  });

  final bool isLocating;
  final bool hasLocation;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 5,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: hasLocation
          ? 'Centralizar na minha localização'
          : 'Minha localização',
      onPressed: onPressed,
      icon: isLocating
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              hasLocation
                  ? Icons.my_location_rounded
                  : Icons.location_searching_rounded,
              color: const Color(0xFF006F58),
            ),
    ),
  );
}

class SearchLinesButton extends StatelessWidget {
  const SearchLinesButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFF004F40),
    elevation: 6,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: 'Abrir busca de linhas',
      onPressed: onPressed,
      icon: const Icon(Icons.search_rounded, color: Colors.white),
    ),
  );
}

class ConnectionErrorCard extends StatelessWidget {
  const ConnectionErrorCard({
    super.key,
    required this.onRetry,
    required this.message,
  });

  final VoidCallback onRetry;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Card(
      margin: const EdgeInsets.all(30),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 42,
              color: Color(0xFFAF3A35),
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    ),
  );
}

BoxDecoration cardDecoration(double radius) => BoxDecoration(
  color: const Color(0xFFFCFEFD),
  borderRadius: BorderRadius.circular(radius),
  boxShadow: const [
    BoxShadow(color: Color(0x27091E2C), blurRadius: 20, offset: Offset(0, 7)),
  ],
);

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

String _distanceLabel(double meters) {
  if (meters < 1000) return '${meters.round()} m';
  return '${(meters / 1000).toStringAsFixed(1)} km';
}
