import 'package:material_ui/material_ui.dart';

import 'repo.dart';
import 'screens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ServerRepo.instance.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SSH Butang',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const ServerListScreen(),
    );
  }
}
