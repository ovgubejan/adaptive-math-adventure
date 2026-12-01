import 'package:flutter/foundation.dart';

/// Read-only source of the currently selected child ID for app services.
abstract interface class ActiveChildProvider implements Listenable {
  String? get activeChildId;
}
