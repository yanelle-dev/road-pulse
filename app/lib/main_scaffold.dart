import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'map_screen.dart';
import 'list_screen.dart';
import 'detect_screen.dart';
import 'profile_screen.dart';

class MainScaffold extends StatefulWidget {
  const MainScaffold({super.key});

  static MainScaffoldState? of(BuildContext context) =>
      context.findAncestorStateOfType<MainScaffoldState>();

  @override
  State<MainScaffold> createState() => MainScaffoldState();
}

class MainScaffoldState extends State<MainScaffold>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  int _prevIndex = 0;
  double _slideDir = 1.0;
  late final AnimationController _tabAnim;
  late final Animation<double> _tabProgress;
  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      MapScreen(onNavigateToTab: switchTab),
      const ListScreen(),
      const DetectScreen(),
      const ProfileScreen(),
    ];
    _tabAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1.0,
    );
    _tabProgress = CurvedAnimation(parent: _tabAnim, curve: kPolotnoEase);
    _tabAnim.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _prevIndex = _currentIndex);
      }
    });
  }

  @override
  void dispose() {
    _tabAnim.dispose();
    super.dispose();
  }

  void switchTab(int index) {
    if (index < 0 || index >= _screens.length || index == _currentIndex) return;
    setState(() {
      _prevIndex = _currentIndex;
      _slideDir = index > _currentIndex ? 1.0 : -1.0;
      _currentIndex = index;
    });
    _tabAnim.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final isAnimating = _prevIndex != _currentIndex;

    return Scaffold(
      extendBody: true,
      body: ClipRect(
        child: Stack(
          children: [
            for (var i = 0; i < _screens.length; i++)
              _buildTabLayer(
                index: i,
                isCurrent: i == _currentIndex,
                isPrev: isAnimating && i == _prevIndex,
                child: _screens[i],
              ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNav(context),
    );
  }

  Widget _buildTabLayer({
    required int index,
    required bool isCurrent,
    required bool isPrev,
    required Widget child,
  }) {
    final visible = isCurrent || isPrev;
    final subtree = Offstage(
      offstage: !visible,
      child: IgnorePointer(
        ignoring: !isCurrent,
        child: TickerMode(enabled: isCurrent, child: child),
      ),
    );

    return AnimatedBuilder(
      key: ValueKey(index),
      animation: _tabProgress,
      child: subtree,
      builder: (context, cached) {
        final double dx;
        if (!visible) {
          dx = 0.0;
        } else {
          final p = _tabProgress.value;
          dx = isCurrent ? (1.0 - p) * _slideDir : -p * _slideDir;
        }
        return FractionalTranslation(
          translation: Offset(dx, 0),
          child: cached,
        );
      },
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    final colors = context.colors;

    return ClipRRect(

      child: ColoredBox(
        color: colors.voidBg,
        child: Container(
          height: 86,
          decoration: BoxDecoration(
            color: colors.glassTab,
            border: Border(
              top: BorderSide(color: colors.edge, width: 1),
            ),
          ),
          child: Row(
            children: [
              _buildNavItem(0, Icons.map_outlined, "Карта"),
              _buildNavItem(1, Icons.format_list_bulleted_rounded, "Дефекты"),
              _buildNavItem(2, Icons.show_chart_rounded, "Запись"),
              _buildNavItem(3, Icons.person_outline, "Профиль"),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final colors = context.colors;
    final isActive = _currentIndex == index;

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => switchTab(index),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 24,
                color: isActive ? colors.markInk : colors.ink3,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontUi,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: isActive ? colors.markInk : colors.ink3,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}