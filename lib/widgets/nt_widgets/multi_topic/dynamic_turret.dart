import 'dart:math';
import 'package:elastic_dashboard/widgets/dialog_widgets/dialog_toggle_switch.dart';
import 'package:flutter/material.dart';
import 'package:dot_cast/dot_cast.dart';
import 'package:provider/provider.dart';
import 'package:elastic_dashboard/widgets/dialog_widgets/dialog_text_input.dart';
import 'package:elastic_dashboard/widgets/nt_widgets/nt_widget.dart';
import 'package:elastic_dashboard/services/text_formatter_builder.dart';
import 'package:elastic_dashboard/services/nt4_client.dart';

// ===== MODEL =====
class TurretModel extends MultiTopicNTWidgetModel {
  @override
  String type = TurretVisualizer.widgetType;

  String get turretAngleTopic => '$topic/turretAngle';
  String get robotHeadingTopic => '$topic/robotHeading';
  
  late NT4Subscription turretAngleSubscription;
  late NT4Subscription robotHeadingSubscription;

  @override
  List<NT4Subscription> get subscriptions => [turretAngleSubscription, robotHeadingSubscription];

  double _deadZoneStart = 0.0;
  double _deadZoneEnd = 5.0;
  bool _lockRotation = false;

  double get deadZoneStart => _deadZoneStart;
  set deadZoneStart(double value) {
    _deadZoneStart = value;
    refresh();
  }

  double get deadZoneEnd => _deadZoneEnd;
  set deadZoneEnd(double value) {
    _deadZoneEnd = value;
    refresh();
  }

  bool get lockRotation => _lockRotation;
  set lockRotation(bool value) {
    _lockRotation = value;
    refresh();
  }

  TurretModel({
    required super.ntConnection,
    required super.preferences,
    required super.topic,
    double deadZoneStart = 0.0,
    double deadZoneEnd = 5.0,
    bool lockRotation = false,
    super.period,
  }) : _deadZoneStart = deadZoneStart,
       _deadZoneEnd = deadZoneEnd,
       _lockRotation = lockRotation,
       super();

  TurretModel.fromJson({
    required super.ntConnection,
    required super.preferences,
    required Map<String, dynamic> jsonData,
  }) : super.fromJson(jsonData: jsonData) {
    _deadZoneStart = tryCast(jsonData['dead_zone_start']) ?? 355.0;
    _deadZoneEnd = tryCast(jsonData['dead_zone_end']) ?? 0.0;
    _lockRotation = tryCast(jsonData['lock_rotation']) ?? false;
  }

  @override
  void initializeSubscriptions() {
    turretAngleSubscription = ntConnection.subscribe(turretAngleTopic, super.period);
    robotHeadingSubscription = ntConnection.subscribe(robotHeadingTopic, super.period);
  }

  @override
  Map<String, dynamic> toJson() => {
    ...super.toJson(),
    'dead_zone_start': _deadZoneStart,
    'dead_zone_end': _deadZoneEnd,
    'lock_rotation': _lockRotation
  };

  @override
  List<Widget> getEditProperties(BuildContext context) => [
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        Flexible(
          child: DialogTextInput(
            onSubmit: (value) {
              double? newStart = double.tryParse(value);
              if (newStart != null) deadZoneStart = newStart;
            },
            formatter: TextFormatterBuilder.decimalTextFormatter(allowNegative: true),
            label: 'Dead Zone Start (deg)',
            initialText: _deadZoneStart.toString(),
          ),
        ),
        Flexible(
          child: DialogTextInput(
            onSubmit: (value) {
              double? newEnd = double.tryParse(value);
              if (newEnd != null) deadZoneEnd = newEnd;
            },
            formatter: TextFormatterBuilder.decimalTextFormatter(allowNegative: true),
            label: 'Dead Zone End (deg)',
            initialText: _deadZoneEnd.toString(),
          ),
        ),
      ],
    ),
    const SizedBox(height: 5),
    Center(
    child: DialogToggleSwitch(
      initialValue: _lockRotation,
      label: 'Lock Robot Rotation',
      onToggle: (value) {
        _lockRotation = value;
      },
    ),
  ),
  ];
}

// ===== VIEW =====
class TurretVisualizer extends NTWidget {
  static const String widgetType = 'Turret';

  const TurretVisualizer({super.key}) : super();

  @override
  Widget build(BuildContext context) {
    TurretModel model = cast(context.watch<NTWidgetModel>());

    return ValueListenableBuilder(
      valueListenable: model.turretAngleSubscription,
      builder: (context, turretData, child) => ValueListenableBuilder(
          valueListenable: model.robotHeadingSubscription,
          builder: (context, robotData, child) {
            double turretAngleRad = tryCast(turretData) ?? 0.0;
            double robotHeadingRad = tryCast(robotData) ?? 0.0;
            
            // Convert to degrees for display
            double turretAngleDeg = turretAngleRad * 180 / pi;
            double robotHeadingDeg = robotHeadingRad * 180 / pi;
            
            // Calculate absolute field angle
            double absoluteAngleDeg = turretAngleDeg + robotHeadingDeg;

            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: CustomPaint(
                    key: ValueKey('$turretAngleRad-$robotHeadingRad'),
                    painter: TurretPainter(
                      turretAngleRad: turretAngleRad,
                      robotHeadingRad: robotHeadingRad,
                      deadZoneStart: model.deadZoneStart,
                      deadZoneEnd: model.deadZoneEnd,
                      lockRotation: model._lockRotation
                    ),
                    child: Container(),
                  ),
                ),
                Text(
                  'Turret: ${turretAngleDeg.toStringAsFixed(1)}° | Robot: ${robotHeadingDeg.toStringAsFixed(1)}°',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  'Field: ${absoluteAngleDeg.toStringAsFixed(1)}°',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ],
            );
          },
        ),
    );
  }
}

// ===== PAINTER =====
class TurretPainter extends CustomPainter {
  final double turretAngleRad;
  final double robotHeadingRad;
  final double deadZoneStart;
  final double deadZoneEnd;
  final bool lockRotation;

  TurretPainter({
    required this.turretAngleRad,
    required this.robotHeadingRad,
    required this.deadZoneStart,
    required this.deadZoneEnd,
    required this.lockRotation
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - 10;

    canvas.save();
    
    // if rotate, rotate the entire canvas by robot heading
    if (!lockRotation) {
      canvas.translate(center.dx, center.dy);
      canvas.rotate(-robotHeadingRad);
      canvas.translate(-center.dx, -center.dy);
    }

    final circlePaint = Paint()
      ..color = Colors.grey
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, radius, circlePaint);

    // Draw dead zone (rotates with robot)
    final deadZonePaint = Paint()
      ..color = Colors.red.withOpacity(0.3)
      ..style = PaintingStyle.fill;
    
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      _degreesToRadians(deadZoneStart - 90),
      _degreesToRadians(deadZoneEnd - deadZoneStart),
      true,
      deadZonePaint,
    );

    // Draw turret arm (relative to rotated robot frame)
    final turretPaint = Paint()
      ..color = Colors.blue
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final angleRad = -turretAngleRad - (pi / 2);
    final endPoint = Offset(
      center.dx + radius * cos(angleRad),
      center.dy + radius * sin(angleRad),
    );

    canvas.drawLine(center, endPoint, turretPaint);

    final centerPaint = Paint()..color = Colors.grey;
    canvas.drawCircle(center, 8, centerPaint);

    canvas.restore();
    
    canvas.save();
    canvas.translate(center.dx, center.dy);
    
    if (!lockRotation) {
      // draw direction indicator
      canvas.rotate(-robotHeadingRad);
      final robotIndicatorPaint = Paint()
        ..color = Colors.green
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      
      canvas.drawLine(
        Offset(0, -radius * 1.0),
        Offset(0, -radius * 1.2),
        robotIndicatorPaint,
      );
    }
    
    canvas.restore();
  }

  double _degreesToRadians(double degrees) => degrees * pi / 180;

  @override
  bool shouldRepaint(TurretPainter oldDelegate) {
    return oldDelegate.turretAngleRad != turretAngleRad ||
           oldDelegate.robotHeadingRad != robotHeadingRad ||
           oldDelegate.deadZoneStart != deadZoneStart ||
           oldDelegate.deadZoneEnd != deadZoneEnd;
  }
}