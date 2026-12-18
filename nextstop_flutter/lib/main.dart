import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'providers/schedule_provider.dart';
import 'providers/theme_provider.dart';
import 'screens/live_map_screen.dart';
import 'screens/shell.dart';
import 'screens/trip_tracker_screen.dart';
import 'services/live_trains.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const NextStopApp());
}

class NextStopApp extends StatelessWidget {
  const NextStopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ScheduleProvider()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => LiveTrains()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) => MaterialApp(
          title: 'Next Stop',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeProvider.themeMode,
          themeAnimationDuration: const Duration(milliseconds: 350),
          initialRoute: '/',
          routes: {
            '/': (context) => const Shell(),
            '/live': (context) {
              final args = ModalRoute.of(context)!.settings.arguments;
              return LiveMapScreen(
                focusTripId: args is String ? args : null,
                standalone: true,
              );
            },
            '/trip_tracker': (context) {
              final args = ModalRoute.of(context)!.settings.arguments;
              if (args is Map) {
                return TripTrackerScreen(
                  tripId: args['tripId'] as String,
                  gtfsRouteId: args['gtfsRouteId'] as String?,
                );
              }
              return TripTrackerScreen(tripId: args as String);
            },
          },
        ),
      ),
    );
  }
}
