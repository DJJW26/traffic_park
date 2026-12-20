import 'package:flutter/material.dart';

import 'client.dart';
import 'pages/driver_home.dart';
import 'pages/sign_in.dart';
import 'pages/park_page.dart';
import 'pages/bill.dart';
import 'pages/book.dart';
import 'pages/home.dart';
import 'pages/traffic.dart';
import 'util/colors.dart';
import 'util/demo_lot.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ParkSmartApp(client: ParkClient()));
}

class ParkSmartApp extends StatelessWidget {
  const ParkSmartApp({super.key, this.client});

  // A missing client selects the standalone demonstration.
  final ParkClient? client;

  @override
  Widget build(BuildContext context) {
    final api = client;
    if (api == null) return _app(null);
    return ListenableBuilder(
      listenable: api,
      builder: (_, _) => _app(api),
    );
  }

  Widget _app(ParkClient? api) {
    return MaterialApp(
      key: ValueKey(api?.username),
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
      home: api == null
          ? const HomePage()
          : api.username == null
          ? _SessionGate(client: api)
          : DriverHome(client: api),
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

class _SessionGate extends StatefulWidget {
  const _SessionGate({required this.client});

  final ParkClient client;

  @override
  State<_SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<_SessionGate> {
  late Future<void> _restore = widget.client.restore();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _restore,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ParkPage(
            children: [
              const PageHeading('Reconnect to the lot'),
              Text(snapshot.error.toString()),
              FilledButton(
                onPressed: () =>
                    setState(() => _restore = widget.client.restore()),
                child: const Text('Retry'),
              ),
              TextButton(
                onPressed: () => Navigator.pushNamed(context, '/home'),
                child: const Text('Explore demo'),
              ),
            ],
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return SignInPage(client: widget.client);
      },
    );
  }
}
