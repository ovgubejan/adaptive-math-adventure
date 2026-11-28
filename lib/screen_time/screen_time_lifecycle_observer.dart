import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'screen_time_controller.dart';

class ScreenTimeLifecycleObserver extends StatefulWidget {
  final Widget child;

  const ScreenTimeLifecycleObserver({
    super.key,
    required this.child,
  });

  @override
  State<ScreenTimeLifecycleObserver> createState() =>
      _ScreenTimeLifecycleObserverState();
}

class _ScreenTimeLifecycleObserverState
    extends State<ScreenTimeLifecycleObserver>
    with WidgetsBindingObserver {
  ScreenTimeController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

 _controller ??= Provider.of<ScreenTimeController?>(
  context,
  listen: false,
);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.resumed) {
        _controller?.startTracking();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller?.startTracking();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _controller?.stopTracking();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.stopTracking();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
