
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../style/palette.dart';
import '../../screen_time/screen_time_controller.dart';
import '../application/family_controller.dart';
import '../navigation/family_navigation.dart';
import '../widgets/family_widgets.dart';

/// Çocuğun ana ekranını sarar: üstte takma adla selamlama ve rol seçimine
/// dönüş düğmesi gösterir. Sardığı ekranın kendisine dokunmaz.
class ChildHomeShell extends StatefulWidget {
  final Widget child;

  const ChildHomeShell({required this.child, super.key});

  @override
  State<ChildHomeShell> createState() => _ChildHomeShellState();
}

class _ChildHomeShellState extends State<ChildHomeShell> {
  ScreenTimeController? _screenTimeController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final controller = Provider.of<ScreenTimeController?>(
      context,
      listen: false,
    );

    if (_screenTimeController != controller) {
      _screenTimeController?.setChildAreaActive(false);
      _screenTimeController = controller;
      _screenTimeController?.setChildAreaActive(true);
    }
  }


  @override
  void dispose() {
    _screenTimeController?.setChildAreaActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = Palette();
    final nickname = context.select<FamilyController, String?>(
      (controller) => controller.profile?.nickname,
    );

    return Column(
      children: [
        const DevModeBanner(),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: widget.child),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Material(
                  type: MaterialType.transparency,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            key: const ValueKey('family-switch-role'),
                            tooltip: 'Kullanıcı değiştir',
                            icon: Icon(
                              Icons.switch_account,
                              color: palette.darkPen,
                            ),
                            onPressed: () =>
                                context.go(FamilyRoutes.rolePicker),
                          ),
                          if (nickname != null)
                            Expanded(
                              child: Text(
                                'Merhaba, $nickname!',
                                key: const ValueKey('family-child-greeting'),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.inkFullOpacity,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
