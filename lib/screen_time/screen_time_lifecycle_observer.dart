import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../family/application/family_controller.dart';
import 'screen_time_controller.dart';

class ScreenTimeLifecycleObserver extends StatefulWidget {
  final Widget child;
  const ScreenTimeLifecycleObserver({super.key, required this.child});
  @override
  State<ScreenTimeLifecycleObserver> createState() =>
      _ScreenTimeLifecycleObserverState();
}

class _ScreenTimeLifecycleObserverState
    extends State<ScreenTimeLifecycleObserver>
    with WidgetsBindingObserver {
  ScreenTimeController? _controller;
  FamilyController? _family;
  bool _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextController = Provider.of<ScreenTimeController?>(
      context,
      listen: false,
    );
    final nextFamily = Provider.of<FamilyController?>(context, listen: false);
    if (_controller != nextController || _family != nextFamily) {
      _family?.removeListener(_sync);
      _controller?.setChildAreaActive(false);
      _controller = nextController;
      _family = nextFamily;
      _family?.addListener(_sync);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sync();
      });
    }
  }

  void _sync() => _controller?.setChildAreaActive(
    _foreground && _family?.role == FamilyRole.child,
  );
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _family?.removeListener(_sync);
    _controller?.setChildAreaActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
