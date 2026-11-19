import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/widgets/scroll_to_top.dart';

class MainLayout extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const MainLayout({
    super.key,
    required this.navigationShell,
  });

  void _goBranch(BuildContext context, int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  Widget _buildNavItem(BuildContext context, int index, IconData icon, String label) {
    final isActive = navigationShell.currentIndex == index;
    // Determine active color based on dark mode vs light mode context
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = AppTheme.primary;
    final inactiveColor = isDark ? Colors.white54 : (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium).withValues(alpha: 0.5);

    return GestureDetector(
      onTap: () => _goBranch(context, index),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            padding: EdgeInsets.all(isActive ? 14 : 8),
            decoration: BoxDecoration(
              color: isActive ? activeColor : Colors.transparent,
              shape: BoxShape.circle,
              boxShadow: isActive ? [
                BoxShadow(color: activeColor.withValues(alpha: 0.3), blurRadius: 10, offset: Offset(0, 4))
              ] : [],
            ),
            child: Icon(
              icon,
              color: isActive ? Colors.white : inactiveColor,
              size: isActive ? 26 : 24,
            ),
          ),
          SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
              color: isActive ? activeColor : inactiveColor,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(settingsProvider).language;
    final isEn = lang == 'en';

    return Scaffold(
      // Botón para volver arriba en las pestañas del comensal
      body: ScrollToTopWrapper(
        resetKey: navigationShell.currentIndex,
        child: navigationShell,
      ),
      bottomNavigationBar: Container(
        padding: EdgeInsets.only(top: 8, bottom: 24),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: Offset(0, -5),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _buildNavItem(context, 0, LucideIcons.compass, isEn ? 'Explore' : 'Explorar'),
            _buildNavItem(context, 1, LucideIcons.map, isEn ? 'Routes' : 'Rutas'),
            _buildNavItem(context, 2, Icons.qr_code_scanner, isEn ? 'Scan' : 'Escanear'),
            _buildNavItem(context, 3, Icons.menu_book_rounded, isEn ? 'My Album' : 'Mi Álbum'),
            _buildNavItem(context, 4, LucideIcons.user, isEn ? 'Profile' : 'Perfil'),
          ],
        ),
      ),
    );
  }
}
