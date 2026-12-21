import 'package:amitas/app.dart';
import 'package:amitas/core/di/service_locator.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configureDependencies();
  runApp(const AmitasApp());
}
