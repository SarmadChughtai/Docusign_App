import 'package:flutter/material.dart';
import 'screen/login_screen.dart';
import 'screen/canvas_workflow_screen.dart';
import 'package:docu_sign/screen/splash_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DocSigner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primaryColor: const Color(0xFF2563EB),
        fontFamily: 'Roboto',
      ),
      home: const SplashScreen(),
    );
  }
}