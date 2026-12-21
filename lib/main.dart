import 'package:flutter/material.dart';

import 'pages/bill.dart';
import 'pages/book.dart';
import 'pages/home.dart';
import 'pages/traffic.dart';
import 'util/colors.dart';
import 'util/demo_lot.dart';

void main() => runApp(const ParkSmartApp());

class ParkSmartApp extends StatelessWidget {
  const ParkSmartApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Park Smart',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: pine),
        scaffoldBackgroundColor: paper,
        fontFamily: 'Roboto',
        appBarTheme: const AppBarThemeData(
          backgroundColor: paper,
          foregroundColor: ink,
          centerTitle: false,
        ),
      ),
      initialRoute: '/home',
      routes: {
        '/home': (_) => const HomePage(),
        '/book': (_) => const BookPage(),
        '/traffic': (_) => const TrafficPage(),
        '/bill': (context) {
          final space = ModalRoute.of(context)?.settings.arguments;
          if (space is! int || space < 1 || space > spaceCount) {
            return const BookPage();
          }
          return BillPage(space: space);
        },
      },
    );
  }
}
