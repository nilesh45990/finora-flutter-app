import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/notifications_api.dart';
import '../services/payments_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

/// App shell port of finora-web `Layout` + `Sidebar` + `Header`.
///
/// - ≥880px: fixed 240px sidebar (220px ≤1024px), like `.sidebar`.
/// - <880px: slide-in drawer (280px) + hamburger, like the web
///   `@media (max-width: 880px)` rules.
/// - Topbar mirrors `.topbar`: title + sub, search, bell, avatar menu.
/// - Floating chat-agent launcher mirrors `.chat-agent-launcher`.
class NavDestination {
  final String id;
  final String label;
  final IconData icon;

  const NavDestination({
    required this.id,
    required this.label,
    required this.icon,
  });
}

// Mirrors `navigation` in finora-web/src/constants/navigation.tsx.
const List<NavDestination> appDestinations = [
  NavDestination(
    id: 'dashboard',
    label: 'Dashboard',
    icon: Icons.dashboard_outlined,
  ),
  NavDestination(
    id: 'transactions',
    label: 'Transactions',
    icon: Icons.receipt_long_outlined,
  ),
  NavDestination(
    id: 'accounts',
    label: 'Accounts',
    icon: Icons.account_balance_wallet_outlined,
  ),
  NavDestination(
    id: 'liabilities',
    label: 'Loans & Debt',
    icon: Icons.credit_card_outlined,
  ),
  NavDestination(
    id: 'categories',
    label: 'Categories',
    icon: Icons.local_offer_outlined,
  ),
  NavDestination(
    id: 'chat-transactions',
    label: 'Chat Agent',
    icon: Icons.chat_bubble_outline,
  ),
  NavDestination(id: 'budget', label: 'Budget', icon: Icons.savings_outlined),
  NavDestination(
    id: 'goals',
    label: 'Goals',
    icon: Icons.emoji_events_outlined,
  ),
  NavDestination(
    id: 'investments',
    label: 'Investments',
    icon: Icons.trending_up,
  ),
  NavDestination(
    id: 'recurring-payments',
    label: 'Recurring Payments',
    icon: Icons.event_repeat_outlined,
  ),
  NavDestination(
    id: 'insights',
    label: 'Insights',
    icon: Icons.lightbulb_outline,
  ),
  NavDestination(
    id: 'reports',
    label: 'Reports',
    icon: Icons.assessment_outlined,
  ),
  NavDestination(
    id: 'notifications',
    label: 'Notifications',
    icon: Icons.notifications_outlined,
  ),
  NavDestination(
    id: 'settings',
    label: 'Settings',
    icon: Icons.settings_outlined,
  ),
  NavDestination(
    id: 'about',
    label: 'About & Legal',
    icon: Icons.info_outline_rounded,
  ),
];

const _navigationGroups = [
  (
    label: 'EVERYDAY',
    ids: ['dashboard', 'transactions', 'accounts', 'chat-transactions'],
  ),
  (
    label: 'PLAN',
    ids: ['liabilities', 'budget', 'goals', 'recurring-payments'],
  ),
  (label: 'GROW', ids: ['investments']),
  (label: 'UNDERSTAND', ids: ['insights', 'reports']),
  (label: 'MORE', ids: ['categories', 'notifications', 'settings', 'about']),
];

class AppShell extends StatefulWidget {
  final String title;
  final String sub;
  final String selectedId;
  final Widget body;
  final Color? backgroundColor;
  final Future<void> Function(String id)? onNavigate;
  final String mobileCoachDestinationId;
  final String backRoute;

  const AppShell({
    super.key,
    required this.title,
    required this.sub,
    required this.selectedId,
    required this.body,
    this.backgroundColor,
    this.onNavigate,
    this.mobileCoachDestinationId = 'insights',
    this.backRoute = '/dashboard',
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  UserProfile? _user;
  AccessSnapshot? _premiumAccess;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _unreadCount = notificationUnreadCount.value;
    notificationUnreadCount.addListener(_syncUnreadCount);
    premiumAccess.addListener(_syncPremiumAccess);
    getCurrentUserProfile().then((profile) {
      if (mounted) setState(() => _user = profile);
    });
    _refreshUnread();
    _refreshPremiumAccess();
  }

  @override
  void dispose() {
    notificationUnreadCount.removeListener(_syncUnreadCount);
    premiumAccess.removeListener(_syncPremiumAccess);
    super.dispose();
  }

  void _syncUnreadCount() {
    if (mounted) setState(() => _unreadCount = notificationUnreadCount.value);
  }

  void _syncPremiumAccess() {
    if (mounted) setState(() => _premiumAccess = premiumAccess.value);
  }

  Future<void> _refreshUnread() async {
    try {
      final count = await fetchUnreadCount();
      if (mounted) setState(() => _unreadCount = count);
    } catch (_) {
      // Navigation remains usable without an unread badge.
    }
  }

  Future<void> _refreshPremiumAccess() async {
    if (widget.selectedId == 'premium') return;
    try {
      final cached = await getCachedPremiumAccess();
      if (cached != null) {
        if (mounted) setState(() => _premiumAccess = cached);
        return;
      }
      await getAccessSnapshot();
    } catch (_) {
      // The rest of the shell remains usable when subscription status fails.
    }
  }

  Future<void> _go(String id) async {
    if (id == widget.selectedId) return;
    if (widget.onNavigate != null) {
      await widget.onNavigate!(id);
      return;
    }
    if (!mounted) return;
    // Dashboard is a real page: reset the stack to it instead of pushing
    // a placeholder (pushNamed avoids an app_shell ↔ dashboard import cycle).
    if (id == 'dashboard') {
      Navigator.of(context).pushNamedAndRemoveUntil('/dashboard', (_) => false);
      return;
    }
    if (id == 'transactions') {
      Navigator.of(context).pushNamed('/transactions');
      return;
    }
    if (id == 'accounts') {
      Navigator.of(context).pushNamed('/accounts');
      return;
    }
    if (id == 'liabilities') {
      Navigator.of(context).pushNamed('/liabilities');
      return;
    }
    if (id == 'categories') {
      Navigator.of(context).pushNamed('/categories');
      return;
    }
    if (id == 'chat-transactions') {
      Navigator.of(context).pushNamed('/chat-transactions');
      return;
    }
    if (id == 'budget') {
      Navigator.of(context).pushNamed('/budget');
      return;
    }
    if (id == 'goals') {
      Navigator.of(context).pushNamed('/goals');
      return;
    }
    if (id == 'investments') {
      Navigator.of(context).pushNamed('/investments');
      return;
    }
    if (id == 'recurring-payments') {
      Navigator.of(context).pushNamed('/recurring-payments');
      return;
    }
    if (id == 'insights') {
      Navigator.of(context).pushNamed('/insights');
      return;
    }
    if (id == 'reports') {
      Navigator.of(context).pushNamed('/reports');
      return;
    }
    if (id == 'notifications') {
      Navigator.of(context).pushNamed('/notifications');
      return;
    }
    if (id == 'settings') {
      Navigator.of(context).pushNamed('/settings');
      return;
    }
    if (id == 'about') {
      Navigator.of(context).pushNamed('/about');
      return;
    }
    if (id == 'premium') {
      Navigator.of(context).pushNamed('/premium');
      return;
    }
    final dest = appDestinations.where((d) => d.id == id).firstOrNull;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ShellPlaceholder(title: dest?.label ?? id, selectedId: id),
      ),
    );
  }

  void _goBack() => goBackOrTo(context, widget.backRoute);

  Future<void> _signOut() async {
    await logout();
    clearPremiumAccess();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  void _showAvatarMenu() {
    final user = _user;
    showDialog(
      context: context,
      builder: (context) => Dialog(
        alignment: Alignment.topRight,
        insetPadding: const EdgeInsets.only(top: 70, right: 16),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
        child: SizedBox(
          width: 280,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 16),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: AppRadii.card,
                          gradient: const LinearGradient(
                            colors: [
                              AppColors.avatarGradientStart,
                              AppColors.avatarGradientEnd,
                            ],
                          ),
                        ),
                        child: Text(
                          user?.initials ?? 'U',
                          style: GoogleFonts.dmSans(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.name ?? 'User',
                              style: GoogleFonts.dmSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              (user?.email.isNotEmpty == true)
                                  ? user!.email
                                  : 'No email found',
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.line),
                const SizedBox(height: 6),
                _menuItem(
                  icon: Icons.settings_outlined,
                  label: 'Profile & Settings',
                  onTap: () {
                    Navigator.of(context).pop();
                    _go('settings');
                  },
                ),
                const Divider(height: 1, color: AppColors.line),
                _menuItem(
                  icon: Icons.logout,
                  label: 'Sign out',
                  danger: true,
                  onTap: () {
                    Navigator.of(context).pop();
                    _signOut();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool danger = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.compact,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: danger ? AppColors.danger : AppColors.ink,
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: GoogleFonts.dmSans(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: danger ? AppColors.danger : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shellBackground =
            widget.backgroundColor ?? AppColors.shellBackground;
        final isDesktop = constraints.maxWidth > 880;
        final sidebarWidth = constraints.maxWidth > 1024 ? 240.0 : 220.0;
        final pagePadding = constraints.maxWidth > 1024
            ? const EdgeInsets.symmetric(horizontal: 28, vertical: 24)
            : constraints.maxWidth > 880
            ? const EdgeInsets.all(20)
            : constraints.maxWidth > 640
            ? const EdgeInsets.symmetric(horizontal: 16, vertical: 18)
            : EdgeInsets.fromLTRB(
                widget.selectedId == 'dashboard' ? 20 : 14,
                12,
                widget.selectedId == 'dashboard' ? 20 : 14,
                0,
              );

        final topBar = _TopBar(
          isHome: widget.selectedId == 'dashboard',
          title: widget.title,
          sub: widget.sub,
          showMenuButton: !isDesktop,
          user: _user,
          unreadCount: _unreadCount,
          onBell: () => _go('notifications'),
          onAvatar: _showAvatarMenu,
          onBack: _goBack,
        );
        final content = constraints.maxWidth <= 640
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  topBar,
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        widget.selectedId == 'dashboard' ? 20 : 14,
                        16,
                        widget.selectedId == 'dashboard' ? 20 : 14,
                        0,
                      ),
                      child: widget.body,
                    ),
                  ),
                ],
              )
            : Padding(
                padding: pagePadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    topBar,
                    Expanded(child: widget.body),
                  ],
                ),
              );

        if (isDesktop) {
          return Scaffold(
            backgroundColor: shellBackground,
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: sidebarWidth,
                  child: _Sidebar(
                    selectedId: widget.selectedId,
                    user: _user,
                    access: _premiumAccess,
                    unreadCount: _unreadCount,
                    onSelect: _go,
                    onSignOut: _signOut,
                  ),
                ),
                Expanded(child: content),
              ],
            ),
            floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
            floatingActionButton: widget.selectedId == 'chat-transactions'
                ? null
                : _chatLauncher(constraints.maxWidth),
          );
        }

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: constraints.maxWidth <= 640
              ? const SystemUiOverlayStyle(
                  statusBarColor: AppColors.primary,
                  statusBarIconBrightness: Brightness.light,
                  statusBarBrightness: Brightness.dark,
                  systemNavigationBarColor: Colors.white,
                  systemNavigationBarIconBrightness: Brightness.dark,
                )
              : const SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: Brightness.dark,
                  statusBarBrightness: Brightness.light,
                  systemNavigationBarColor: Colors.white,
                  systemNavigationBarIconBrightness: Brightness.dark,
                ),
          child: Scaffold(
            backgroundColor: shellBackground,
            drawer: Drawer(
              width: 280,
              shape: const RoundedRectangleBorder(),
              child: _Sidebar(
                selectedId: widget.selectedId,
                user: _user,
                access: _premiumAccess,
                unreadCount: _unreadCount,
                showClose: true,
                onSignOut: _signOut,
                onSelect: (id) async {
                  Navigator.of(context).pop();
                  await _go(id);
                },
              ),
            ),
            body: SafeArea(bottom: constraints.maxWidth > 640, child: content),
            bottomNavigationBar: constraints.maxWidth <= 640
                ? Builder(
                    builder: (navContext) => _MobileBottomBar(
                      selectedId: widget.selectedId,
                      unreadCount: _unreadCount,
                      coachDestinationId: widget.mobileCoachDestinationId,
                      onSelect: _go,
                      onMore: () => Scaffold.of(navContext).openDrawer(),
                    ),
                  )
                : null,
            floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
            floatingActionButton:
                constraints.maxWidth > 640 &&
                    widget.selectedId != 'chat-transactions'
                ? _chatLauncher(constraints.maxWidth)
                : null,
          ),
        );
      },
    );
  }

  Widget _chatLauncher(double maxWidth) {
    final compact = maxWidth <= 640;
    // NOTE: Do NOT set `alignment` on the Container here.
    // A Container with alignment + null width expands to maxWidth,
    // which is why the launcher was stretching into a full-width bar
    // on desktop instead of floating as a pill.
    return Material(
      elevation: 8,
      borderRadius: AppRadii.pill,
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _go('chat-transactions'),
        borderRadius: AppRadii.pill,
        child: Container(
          height: 48,
          padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 17),
          width: compact ? 48 : null,
          decoration: BoxDecoration(
            borderRadius: AppRadii.pill,
            border: Border.all(color: Colors.white.withValues(alpha: 0.32)),
            gradient: const LinearGradient(
              colors: [
                AppColors.balanceGradientStart,
                AppColors.balanceGradientEnd,
              ],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x474D3EBE),
                blurRadius: 30,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (compact)
                const Icon(
                  Icons.chat_bubble_outline,
                  size: 21,
                  color: Colors.white,
                )
              else ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.chat_bubble_outline,
                  size: 21,
                  color: Colors.white,
                ),
                const SizedBox(width: 9),
                Text(
                  'Chat Agent',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final String selectedId;
  final UserProfile? user;
  final AccessSnapshot? access;
  final int unreadCount;
  final bool showClose;
  final Future<void> Function(String id) onSelect;
  final VoidCallback onSignOut;

  const _Sidebar({
    required this.selectedId,
    required this.user,
    required this.access,
    required this.unreadCount,
    required this.onSelect,
    required this.onSignOut,
    this.showClose = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 20, 8, 18),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: AppRadii.compact,
                      gradient: const LinearGradient(
                        colors: [AppColors.primary, AppColors.logoGradientEnd],
                      ),
                    ),
                    child: Text(
                      'F',
                      style: GoogleFonts.dmSans(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      Branding.productName,
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  if (showClose)
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: AppColors.muted),
                      tooltip: 'Close menu',
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final group in _navigationGroups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                      child: Text(
                        group.label,
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .8,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                    for (final dest in appDestinations.where(
                      (destination) => group.ids.contains(destination.id),
                    ))
                      _NavTile(
                        dest: dest,
                        active: dest.id == selectedId,
                        badgeCount: dest.id == 'notifications'
                            ? unreadCount
                            : 0,
                        onTap: () => onSelect(dest.id),
                      ),
                  ],
                  if (access?.active == true)
                    _NavTile(
                      dest: const NavDestination(
                        id: 'premium',
                        label: 'Plan & Payments',
                        icon: Icons.workspace_premium_outlined,
                      ),
                      active: selectedId == 'premium',
                      badgeCount: 0,
                      onTap: () => onSelect('premium'),
                    ),
                  const SizedBox(height: 12),
                  if (access?.active == false)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.upgradeCardBackground,
                        borderRadius: AppRadii.card,
                        border: Border.all(color: AppColors.upgradeCardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '⭐ Upgrade to Premium',
                            style: GoogleFonts.dmSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Unlock AI insights, forecasts and reports.',
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              color: AppColors.bodyText,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () => onSelect('premium'),
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size.fromHeight(36),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                ),
                                textStyle: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: AppRadii.compact,
                                ),
                              ),
                              child: const Text('Upgrade Now'),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          AppColors.avatarGradientStart,
                          AppColors.avatarGradientEnd,
                        ],
                      ),
                    ),
                    child: Text(
                      user?.initials ?? 'U',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'User',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        Text(
                          (user?.email.isNotEmpty == true)
                              ? user!.email
                              : 'No email found',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onSignOut,
                    tooltip: 'Sign out',
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 19,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  final NavDestination dest;
  final bool active;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavTile({
    required this.dest,
    required this.active,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: active ? AppColors.primarySoft : Colors.transparent,
        borderRadius: AppRadii.control,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.control,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  dest.icon,
                  size: 18,
                  color: active ? AppColors.primary : AppColors.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    dest.label,
                    style: GoogleFonts.dmSans(
                      fontSize: 13.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? AppColors.primary : AppColors.muted,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 22),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: AppRadii.pill,
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : '$badgeCount',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.dangerInk,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final bool isHome;
  final String title;
  final String sub;
  final bool showMenuButton;
  final UserProfile? user;
  final int unreadCount;
  final VoidCallback onBell;
  final VoidCallback onAvatar;
  final VoidCallback onBack;

  const _TopBar({
    required this.isHome,
    required this.title,
    required this.sub,
    required this.showMenuButton,
    required this.user,
    required this.unreadCount,
    required this.onBell,
    required this.onAvatar,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth <= 640;
        if (narrow) {
          final condensedPeriod = constraints.maxWidth < 400;
          return Container(
            color: AppColors.primary,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                _HeaderIconButton(
                  icon: isHome ? Icons.menu_rounded : Icons.arrow_back_rounded,
                  tooltip: isHome ? 'Open menu' : 'Back',
                  onTap: isHome
                      ? () => Scaffold.of(context).openDrawer()
                      : onBack,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.25,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _PeriodPill(
                  compact: true,
                  condensed: condensedPeriod,
                  inverted: true,
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!isHome) ...[
                    _HeaderBackButton(onTap: onBack),
                    const SizedBox(width: 12),
                  ],
                  if (showMenuButton) ...[
                    _ToolButton(
                      icon: Icons.menu,
                      tooltip: 'Open menu',
                      onTap: () => Scaffold.of(context).openDrawer(),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: GoogleFonts.dmSans(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          sub,
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!narrow) const _PeriodPill(),
                  if (!narrow) const SizedBox(width: 12),
                  _BellButton(unreadCount: unreadCount, onTap: onBell),
                  const SizedBox(width: 12),
                  _AvatarButton(
                    initials: user?.initials ?? 'U',
                    onTap: onAvatar,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MobileBottomBar extends StatelessWidget {
  final String selectedId;
  final int unreadCount;
  final String coachDestinationId;
  final Future<void> Function(String id) onSelect;
  final VoidCallback onMore;

  const _MobileBottomBar({
    required this.selectedId,
    required this.unreadCount,
    required this.coachDestinationId,
    required this.onSelect,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xF7FFFFFF),
        border: Border(top: BorderSide(color: AppColors.line, width: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Color(0x10211D35),
            blurRadius: 20,
            offset: Offset(0, -5),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
            child: Row(
              children: [
                _item(Icons.home_rounded, 'Home', 'dashboard'),
                _item(Icons.receipt_long_outlined, 'Activity', 'transactions'),
                _item(
                  Icons.auto_awesome_rounded,
                  'Coach',
                  coachDestinationId,
                  prominent: true,
                ),
                _item(Icons.pie_chart_outline_rounded, 'Budget', 'budget'),
                _item(
                  Icons.more_horiz_rounded,
                  'More',
                  'more',
                  badgeCount: unreadCount,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(
    IconData icon,
    String label,
    String id, {
    bool prominent = false,
    int badgeCount = 0,
  }) {
    final primaryIds = {
      'dashboard',
      'transactions',
      coachDestinationId,
      'budget',
    };
    final active =
        selectedId == id || (id == 'more' && !primaryIds.contains(selectedId));
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: id == 'more' ? onMore : () => onSelect(id),
          borderRadius: AppRadii.card,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 42,
                height: 30,
                alignment: Alignment.center,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      icon,
                      size: prominent ? 23 : 22,
                      color: active ? AppColors.primary : AppColors.muted,
                    ),
                    if (badgeCount > 0)
                      Positioned(
                        top: 1,
                        right: 4,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: AppColors.danger,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppColors.primary : AppColors.muted,
                ),
              ),
              const SizedBox(height: 3),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: active ? 20 : 0,
                height: 2,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: AppRadii.pill,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        minimumSize: const Size.square(40),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(icon, size: 24),
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ToolButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: AppRadii.control,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.control,
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadii.control,
            border: Border.all(color: AppColors.line),
          ),
          child: Icon(icon, size: 18, color: AppColors.ink),
        ),
      ),
    );
  }
}

class _HeaderBackButton extends StatelessWidget {
  final VoidCallback onTap;

  const _HeaderBackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Back',
      child: Material(
        color: AppColors.primarySoft.withValues(alpha: .72),
        shape: CircleBorder(
          side: BorderSide(color: AppColors.primary.withValues(alpha: .14)),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: const SizedBox.square(
            dimension: 36,
            child: Icon(
              Icons.arrow_back_rounded,
              size: 19,
              color: AppColors.primaryStrong,
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarButton extends StatelessWidget {
  final String initials;
  final VoidCallback onTap;

  const _AvatarButton({required this.initials, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: 'Profile and settings',
      icon: CircleAvatar(
        radius: 20,
        backgroundColor: AppColors.primarySoft,
        child: Text(
          initials,
          style: GoogleFonts.dmSans(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryStrong,
          ),
        ),
      ),
    );
  }
}

/// Simple stand-in for routes that don't have a Flutter page yet.
class ShellPlaceholder extends StatelessWidget {
  final String title;
  final String selectedId;

  const ShellPlaceholder({
    super.key,
    required this.title,
    required this.selectedId,
  });

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: title,
      sub: '',
      selectedId: selectedId,
      body: Center(
        child: Text(
          '$title — coming soon',
          style: GoogleFonts.dmSans(color: AppColors.muted),
        ),
      ),
    );
  }
}

/// Bell with an unread dot (mirrors `.icon-btn .dot`).
class _BellButton extends StatelessWidget {
  final int unreadCount;
  final VoidCallback onTap;

  const _BellButton({required this.unreadCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: unreadCount > 0
          ? '$unreadCount unread notifications'
          : 'Notifications',
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(
            Icons.notifications_outlined,
            size: 25,
            color: AppColors.bodyText,
          ),
          if (unreadCount > 0)
            Positioned(
              top: -1,
              right: -1,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.danger,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Global reporting-period control.
///
/// Month selections can be moved one month at a time. Tapping the label opens
/// the full picker for presets, an exact month, or a custom date range.
class _PeriodPill extends StatelessWidget {
  final bool compact;
  final bool condensed;
  final bool inverted;

  const _PeriodPill({
    this.compact = false,
    this.condensed = false,
    this.inverted = false,
  });

  static final DateTime _firstMonth = DateTime(2000);

  Future<void> _openPicker(BuildContext context) {
    if (compact) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
        ),
        builder: (_) => const SafeArea(
          top: false,
          child: SingleChildScrollView(child: _PeriodPickerDialog()),
        ),
      );
    }

    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.card),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: const SingleChildScrollView(child: _PeriodPickerDialog()),
        ),
      ),
    );
  }

  DateTime? _selectedMonth(PeriodSelection period) {
    if (period.mode != PeriodMode.month || !period.isValid) return null;
    return DateTime.tryParse('${period.month}-01T00:00:00');
  }

  bool _canGoBack(PeriodSelection period) {
    final selected = _selectedMonth(period);
    return selected != null && selected.isAfter(_firstMonth);
  }

  bool _canGoForward(PeriodSelection period) {
    final selected = _selectedMonth(period);
    if (selected == null) return false;
    final now = DateTime.now();
    return selected.isBefore(DateTime(now.year, now.month));
  }

  void _moveMonth(PeriodSelection period, int offset) {
    final selected = _selectedMonth(period);
    if (selected == null) return;
    final next = DateTime(selected.year, selected.month + offset);
    final token = '${next.year}-${next.month.toString().padLeft(2, '0')}';
    periodStore.setPeriod(PeriodSelection.month(token));
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PeriodSelection>(
      valueListenable: periodStore,
      builder: (context, period, _) {
        final isMonth = period.mode == PeriodMode.month && period.isValid;
        final label = isMonth
            ? DateFormat(
                condensed
                    ? 'MMM yy'
                    : compact
                    ? 'MMM y'
                    : 'MMMM y',
              ).format(_selectedMonth(period)!)
            : period.label;
        final canGoBack = _canGoBack(period);
        final canGoForward = _canGoForward(period);

        return Container(
          constraints: BoxConstraints(
            minHeight: compact ? 32 : 48,
            minWidth: compact ? 0 : 210,
          ),
          decoration: BoxDecoration(
            color: compact
                ? inverted
                      ? Colors.white.withValues(alpha: .14)
                      : AppColors.primarySoft.withValues(alpha: .65)
                : Colors.white,
            borderRadius: compact ? AppRadii.control : AppRadii.card,
            border: Border.all(
              color: inverted
                  ? Colors.white.withValues(alpha: .25)
                  : AppColors.primary.withValues(alpha: compact ? .12 : .18),
            ),
            boxShadow: compact
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x0F171529),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isMonth && !compact)
                _MonthStepButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: 'Previous month',
                  onTap: canGoBack ? () => _moveMonth(period, -1) : null,
                  compact: compact,
                ),
              Flexible(
                child: InkWell(
                  onTap: () => _openPicker(context),
                  borderRadius: compact ? AppRadii.compact : AppRadii.control,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: compact ? 30 : 46),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact
                            ? condensed
                                  ? 6
                                  : 8
                            : isMonth
                            ? 6
                            : 14,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if ((compact && !condensed) || !isMonth) ...[
                            Icon(
                              Icons.calendar_today_outlined,
                              size: compact ? 14 : 16,
                              color: inverted
                                  ? Colors.white
                                  : AppColors.primary,
                            ),
                            SizedBox(width: compact ? 5 : 8),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.dmSans(
                                fontSize: compact ? 12 : 14,
                                fontWeight: FontWeight.w600,
                                color: inverted ? Colors.white : AppColors.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: compact ? 16 : 18,
                            color: inverted
                                ? Colors.white.withValues(alpha: .8)
                                : AppColors.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (isMonth && !compact)
                _MonthStepButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: 'Next month',
                  onTap: canGoForward ? () => _moveMonth(period, 1) : null,
                  compact: compact,
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MonthStepButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool compact;

  const _MonthStepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      constraints: BoxConstraints.tightFor(
        width: compact ? 30 : 44,
        height: compact ? 30 : 46,
      ),
      padding: EdgeInsets.zero,
      splashRadius: 20,
      icon: Icon(
        icon,
        size: compact ? 18 : 22,
        color: onTap == null
            ? AppColors.muted.withValues(alpha: .35)
            : AppColors.primary,
      ),
    );
  }
}

class _PeriodPickerDialog extends StatefulWidget {
  const _PeriodPickerDialog();

  @override
  State<_PeriodPickerDialog> createState() => _PeriodPickerDialogState();
}

class _PeriodPickerDialogState extends State<_PeriodPickerDialog> {
  late PeriodSelection _draft;
  bool _isMonthTab = true;

  @override
  void initState() {
    super.initState();
    _draft = periodStore.value;
    _isMonthTab = _draft.mode == PeriodMode.month;
  }

  List<String> _recentMonths() {
    final now = DateTime.now();
    return List.generate(
      12,
      (i) =>
          formatDateOnly(DateTime(now.year, now.month - i, 1)).substring(0, 7),
    );
  }

  String _monthLabel(String month) {
    final date = DateTime.tryParse('$month-01T00:00:00');
    if (date == null) return month;
    return '${_monthName(date.month)} ${date.year}';
  }

  String _monthName(int month) => const [
    '',
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][month.clamp(1, 12)];

  Future<void> _pickDate(bool isStart) async {
    final current = _draft.mode == PeriodMode.range
        ? DateTime.tryParse(
            '${isStart ? _draft.fromDate : _draft.toDate}T00:00:00',
          )
        : DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    final value = formatDateOnly(picked);
    setState(() {
      if (_draft.mode != PeriodMode.range) {
        _draft = PeriodSelection.range(value, value);
      } else if (isStart) {
        _draft = PeriodSelection.range(value, _draft.toDate);
      } else {
        _draft = PeriodSelection.range(_draft.fromDate, value);
      }
    });
  }

  void _selectMonth(DateTime date) {
    setState(() {
      _draft = PeriodSelection.month(formatDateOnly(date).substring(0, 7));
      _isMonthTab = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final draftValid = _draft.isValid;
    final rangeError =
        _draft.mode == PeriodMode.range &&
        _draft.fromDate.isNotEmpty &&
        _draft.toDate.isNotEmpty &&
        _draft.fromDate.compareTo(_draft.toDate) > 0;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _preset('This month', () => _selectMonth(DateTime.now())),
              _preset('Last month', () {
                final now = DateTime.now();
                _selectMonth(DateTime(now.year, now.month - 1, 1));
              }),
              _preset('Last 30 days', () {
                final end = DateTime.now();
                final start = end.subtract(const Duration(days: 29));
                setState(() {
                  _draft = PeriodSelection.range(
                    formatDateOnly(start),
                    formatDateOnly(end),
                  );
                  _isMonthTab = false;
                });
              }),
              _preset('Year to date', () {
                final today = DateTime.now();
                setState(() {
                  _draft = PeriodSelection.range(
                    '${today.year}-01-01',
                    formatDateOnly(today),
                  );
                  _isMonthTab = false;
                });
              }),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.shellBackground,
              borderRadius: AppRadii.compact,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _tab('Month', _isMonthTab, () {
                    setState(() {
                      _isMonthTab = true;
                      final month = _draft.mode == PeriodMode.month
                          ? _draft.month
                          : _draft.fromDate.length >= 7
                          ? _draft.fromDate.substring(0, 7)
                          : formatDateOnly(DateTime.now()).substring(0, 7);
                      _draft = PeriodSelection.month(month);
                    });
                  }),
                ),
                Expanded(
                  child: _tab('Custom range', !_isMonthTab, () {
                    setState(() {
                      _isMonthTab = false;
                      if (_draft.mode != PeriodMode.range) {
                        final parts = _draft.month
                            .split('-')
                            .map(int.tryParse)
                            .toList();
                        final year = parts.isNotEmpty
                            ? parts[0] ?? DateTime.now().year
                            : DateTime.now().year;
                        final month = parts.length > 1
                            ? parts[1] ?? DateTime.now().month
                            : DateTime.now().month;
                        final lastDay = DateTime(year, month + 1, 0).day;
                        final mm = month.toString().padLeft(2, '0');
                        _draft = PeriodSelection.range(
                          '$year-$mm-01',
                          '$year-$mm-${lastDay.toString().padLeft(2, '0')}',
                        );
                      }
                    });
                  }),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_isMonthTab)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.line),
                borderRadius: AppRadii.compact,
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value:
                      _recentMonths().contains(
                        _draft.mode == PeriodMode.month ? _draft.month : '',
                      )
                      ? _draft.month
                      : null,
                  hint: Text(
                    _draft.mode == PeriodMode.month
                        ? _monthLabel(_draft.month)
                        : 'Select month',
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      color: AppColors.ink,
                    ),
                  ),
                  isExpanded: true,
                  items: [
                    for (final m in _recentMonths())
                      DropdownMenuItem(
                        value: m,
                        child: Text(
                          _monthLabel(m),
                          style: GoogleFonts.dmSans(
                            fontSize: 13,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                  ],
                  onChanged: (m) {
                    if (m == null) return;
                    setState(() => _draft = PeriodSelection.month(m));
                  },
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _dateField(
                    'Start date',
                    _draft.mode == PeriodMode.range ? _draft.fromDate : '',
                    () => _pickDate(true),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _dateField(
                    'End date',
                    _draft.mode == PeriodMode.range ? _draft.toDate : '',
                    () => _pickDate(false),
                  ),
                ),
              ],
            ),
          if (rangeError)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'End date must be on or after start date.',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: AppColors.danger,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed: draftValid
                    ? () {
                        periodStore.setPeriod(_draft);
                        Navigator.of(context).pop();
                      }
                    : null,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: GoogleFonts.dmSans(fontWeight: FontWeight.w700),
                  shape: RoundedRectangleBorder(borderRadius: AppRadii.compact),
                ),
                child: const Text('Apply'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _preset(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.compact,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.line),
          borderRadius: AppRadii.compact,
        ),
        child: Text(
          label,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.ink),
        ),
      ),
    );
  }

  Widget _tab(String label, bool pressed, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.compact,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: pressed ? Colors.white : Colors.transparent,
          borderRadius: AppRadii.compact,
          boxShadow: pressed
              ? [
                  const BoxShadow(
                    color: Color(0x1A141729),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: GoogleFonts.dmSans(
            fontSize: 13,
            fontWeight: pressed ? FontWeight.w700 : FontWeight.w400,
            color: pressed ? AppColors.ink : AppColors.muted,
          ),
        ),
      ),
    );
  }

  Widget _dateField(String label, String value, VoidCallback onTap) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: AppRadii.compact,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.line),
              borderRadius: AppRadii.compact,
            ),
            child: Text(
              value.isEmpty ? 'Select date' : value,
              style: GoogleFonts.dmSans(
                fontSize: 13,
                color: value.isEmpty ? AppColors.muted : AppColors.ink,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Notifications popover (mirrors the Header notification popover).
class _NotificationsPanel extends StatefulWidget {
  final Future<void> Function(String id) onNavigate;

  const _NotificationsPanel({required this.onNavigate});

  @override
  State<_NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<_NotificationsPanel> {
  List<NotificationItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        fetchNotifications(limit: 8),
        fetchUnreadCount(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<NotificationItem>;
        _loading = false;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications';
        _loading = false;
      });
    }
  }

  Future<void> _markAllRead() async {
    try {
      await markAllNotificationsRead();
      if (!mounted) return;
      setState(() {
        _items = [
          for (final n in _items)
            NotificationItem(
              id: n.id,
              title: n.title,
              message: n.message,
              severity: n.severity,
              source: n.source,
              entityType: n.entityType,
              entityId: n.entityId,
              isRead: true,
              createdAt: n.createdAt,
            ),
        ];
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not mark notifications read')),
      );
    }
  }

  Future<void> _open(NotificationItem n) async {
    if (!n.isRead) {
      try {
        await markNotificationRead(n.id);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update notification')),
        );
        return;
      }
    }
    final dest = n.destinationId;
    if (!mounted) return;
    Navigator.of(context).pop();
    if (dest != null) await widget.onNavigate(dest);
  }

  Future<void> _dismiss(NotificationItem n) async {
    try {
      await dismissNotification(n.id);
      if (!mounted) return;
      setState(() => _items = _items.where((e) => e.id != n.id).toList());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not dismiss notification')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = _items.where((n) => !n.isRead).length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Text(
                'Notifications',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: unread == 0 ? null : _markAllRead,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Mark all read',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary.withValues(
                      alpha: unread == 0 ? 0.5 : 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.line),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: _loading
                ? Padding(
                    padding: const EdgeInsets.all(28),
                    child: Center(
                      child: Text(
                        'Loading notifications…',
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  )
                : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(28),
                    child: Center(
                      child: Text(
                        _error!,
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  )
                : _items.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(28),
                    child: Center(
                      child: Text(
                        "You're all caught up.",
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: _items.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: AppColors.line),
                    itemBuilder: (context, i) {
                      final n = _items[i];
                      final tone = n.tone == 'red'
                          ? AppColors.danger
                          : n.tone == 'blue'
                          ? AppColors.info
                          : AppColors.success;
                      return Container(
                        color: n.isRead
                            ? Colors.white
                            : AppColors.primarySoft.withValues(alpha: 0.45),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => _open(n),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    12,
                                    4,
                                    12,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              n.title,
                                              style: GoogleFonts.dmSans(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: tone,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            relativeTime(n.createdAt),
                                            style: GoogleFonts.dmSans(
                                              fontSize: 12,
                                              color: AppColors.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        n.message,
                                        style: GoogleFonts.dmSans(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: AppColors.bodyText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => _dismiss(n),
                              icon: const Icon(
                                Icons.close,
                                size: 16,
                                color: AppColors.muted,
                              ),
                              tooltip: 'Dismiss ${n.title}',
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}
