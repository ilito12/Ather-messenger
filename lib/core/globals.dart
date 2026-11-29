import 'package:flutter/material.dart';

/// Глобальные ключи и объекты, доступные всем сервисам.
/// Вынесено сюда, чтобы избежать циклических импортов main.dart.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();