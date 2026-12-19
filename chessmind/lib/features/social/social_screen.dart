import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/chessmind_api_client.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lotus_components.dart';
import '../../core/widgets/responsive_layout.dart';
import '../multiplayer/multiplayer_controller.dart';
import 'boss_challenge_section.dart';
import 'friend_puzzles.dart';
import 'rivalry_sheet.dart';
import 'social_controller.dart';
import '../../core/audio/app_haptics.dart';

class SocialScreen extends ConsumerStatefulWidget {
  const SocialScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<SocialScreen> createState() => _SocialScreenState();
}

class _SocialScreenState extends ConsumerState<SocialScreen> {
  int _tabIndex = 0;
  final _searchCtrl = TextEditingController();
  final _clubMsgCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(socialControllerProvider.notifier).loadAll();
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _clubMsgCtrl.dispose();
    super.dispose();
  }

  Color _presenceColor(String presence, Color muted) => switch (presence) {
        'online' => AppColors.emerald,
        'queueing' => AppColors.amber,
        'playing' => AppColors.sky,
        _ => muted,
      };

  String _presenceLabel(String presence, bool isAr) => switch (presence) {
        'online' => isAr ? 'متصل الآن' : 'Online',
        'queueing' => isAr ? 'يبحث عن مباراة' : 'Queueing',
        'playing' => isAr ? 'يلعب حالياً' : 'Playing',
        _ => isAr ? 'غير متصل' : 'Offline',
      };

  Future<void> _challengePlayer(ApiSocialPlayer p) async {
    appHaptic(ref, AppHapticKind.light);
    final mpCtrl = ref.read(multiplayerControllerProvider.notifier);
    await mpCtrl.sendChallenge(p.userId);
    if (!mounted) return;
    context.push('/multiplayer');
  }

  Future<void> _openRivalry(ApiSocialPlayer friend, bool isAr) async {
    appHaptic(ref, AppHapticKind.light);
    final future = ref.read(socialControllerProvider.notifier).loadRivalry(friend.userId);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
          child: FutureBuilder<ApiRivalry?>(
            future: future,
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final data = snap.data;
              if (data == null) {
                return Padding(
                  padding: const EdgeInsets.all(28),
                  child: Text(
                    isAr ? 'تعذّر تحميل المنافسة الآن.' : 'Could not load the rivalry right now.',
                    textAlign: TextAlign.center,
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                child: RivalryView(
                  rivalry: data,
                  isArabic: isAr,
                  bossSection: BossChallengeSection(
                    friendUserId: friend.userId,
                    friendName: data.friendName,
                  ),
                  onChallenge: friend.presence == 'online'
                      ? () {
                          Navigator.of(ctx).pop();
                          _challengePlayer(friend);
                        }
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _rivalryHeroCard(ApiSocialPlayer rival, bool isAr, Color muted) {
    final lead = rival.h2hWins + rival.h2hDraws * 0.5;
    final trail = rival.h2hLosses + rival.h2hDraws * 0.5;
    final leaderLine = rival.h2hGames == 0
        ? (isAr ? 'لم تلعبا بعد — ابدأ المنافسة!' : 'No games yet — start the rivalry!')
        : (lead > trail
            ? (isAr ? 'أنت المتصدّر' : 'You lead')
            : (lead < trail
                ? (isAr ? '${rival.displayName} يتصدّر' : '${rival.displayName} leads')
                : (isAr ? 'متعادلان' : 'All square')));
    return LotusElevatedCard(
      key: const ValueKey('rivalry_hero'),
      padding: const EdgeInsets.all(14),
      onTap: () => _openRivalry(rival, isAr),
      child: Row(
        children: [
          const Icon(Icons.local_fire_department_rounded, color: AppColors.lotusOrange, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'منافسة الأصدقاء: أنت ضد ${rival.displayName}' : 'Friends Rivalry: You vs ${rival.displayName}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  isAr
                      ? '${rival.h2hWins} فوز • ${rival.h2hDraws} تعادل • ${rival.h2hLosses} خسارة — $leaderLine'
                      : '${rival.h2hWins}W • ${rival.h2hDraws}D • ${rival.h2hLosses}L — $leaderLine',
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
                Text(
                  isAr ? 'اضغط لعرض تحدي الأسبوع وآخر المباريات' : 'Tap for the weekly challenge & last games',
                  style: const TextStyle(fontSize: 12, color: AppColors.lotusOrange),
                ),
              ],
            ),
          ),
          const LotusChevron(),
        ],
      ),
    );
  }

  static String _clubColorLabel(String key, bool isAr) => switch (key) {
        'blue' => isAr ? 'أزرق' : 'Blue',
        'emerald' => isAr ? 'زمردي' : 'Emerald',
        'gold' => isAr ? 'ذهبي' : 'Gold',
        'purple' => isAr ? 'بنفسجي' : 'Purple',
        'crimson' => isAr ? 'قرمزي' : 'Crimson',
        _ => key,
      };

  Future<void> _openCreateClubDialog(bool isAr) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var color = 'blue';
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setD) => AlertDialog(
            title: Text(isAr ? 'إنشاء نادي شطرنج جديد' : 'Create New Club'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: isAr ? 'اسم النادي' : 'Club Name',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: isAr ? 'وصف قصير' : 'Description',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: ['blue', 'emerald', 'gold', 'purple', 'crimson']
                      .map(
                        (c) => ChoiceChip(
                          label: Text(_clubColorLabel(c, isAr)),
                          selected: color == c,
                          onSelected: (_) => setD(() => color = c),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(isAr ? 'إلغاء' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  if (nameCtrl.text.trim().length < 2) return;
                  final name = nameCtrl.text;
                  final desc = descCtrl.text;
                  Navigator.of(ctx).pop();
                  await ref.read(socialControllerProvider.notifier).createClub(
                        name: name,
                        description: desc,
                        badgeColor: color,
                      );
                },
                child: Text(isAr ? 'إنشاء' : 'Create'),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameCtrl.dispose();
      descCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(settingsProvider.select((s) => s.isArabic));
    final social = ref.watch(socialControllerProvider);
    final ctrl = ref.read(socialControllerProvider.notifier);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final muted = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isAr ? 'المجتمع والمتصدرون' : 'Social & Leaderboards',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
        ),
        actions: [
          IconButton(
            tooltip: isAr ? 'تحديث' : 'Refresh',
            onPressed: social.isLoading ? null : ctrl.loadAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ResponsiveContentBox(
          maxWidth: 940,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LotusUnderlineTabs(
                  labels: isAr
                      ? const ['الأصدقاء', 'المتصدرون', 'الأندية']
                      : const ['Friends', 'Leaderboard', 'Clubs'],
                  selectedIndex: _tabIndex,
                  onChanged: (idx) {
                    appHaptic(ref);
                    setState(() => _tabIndex = idx);
                  },
                ),
              ),
              if (social.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.coral.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.coral.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.cloud_off_rounded,
                          size: 18,
                          color: AppColors.coral,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isAr
                                ? 'تعذّر الاتصال بخادم المجتمع حالياً. تحقق من الاتصال وحاول مجدداً.'
                                : 'Could not reach the community server. Check your connection and retry.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.coral,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: social.isLoading ? null : ctrl.loadAll,
                          child: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: switch (_tabIndex) {
                    0 => _buildFriendsTab(context, social, ctrl, isAr, muted),
                    1 => _buildLeaderboardTab(context, social, ctrl, isAr, muted),
                    _ => _buildClubsTab(context, social, ctrl, isAr, muted),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFriendsTab(
    BuildContext context,
    SocialState social,
    SocialController ctrl,
    bool isAr,
    Color muted,
  ) {
    return ListView(
      key: const ValueKey('friends_tab'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        LotusElevatedCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onSubmitted: ctrl.searchUsers,
                  decoration: InputDecoration(
                    hintText: isAr
                        ? 'ابحث عن لاعب بالاسم أو المعرّف...'
                        : 'Search player by name or ID...',
                    prefixIcon: const Icon(Icons.person_search_rounded),
                    isDense: true,
                    border: InputBorder.none,
                  ),
                ),
              ),
              FilledButton.tonal(
                onPressed: () {
                  appHaptic(ref);
                  ctrl.searchUsers(_searchCtrl.text);
                },
                child: Text(isAr ? 'بحث' : 'Search'),
              ),
            ],
          ),
        ),
        if (social.myUserId != null) ...[
          const SizedBox(height: 8),
          Row(
            key: const ValueKey('my_player_id'),
            children: [
              Icon(Icons.badge_outlined, size: 16, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAr
                      ? 'معرّفك لإضافتك كصديق: ${social.myUserId}'
                      : 'Your friend ID: ${social.myUserId}',
                  style: TextStyle(fontSize: 12, color: muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: social.myUserId!));
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(content: Text(isAr ? 'تم نسخ المعرّف' : 'ID copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(isAr ? 'نسخ' : 'Copy'),
              ),
            ],
          ),
        ],
        if (social.searchResults.isNotEmpty) ...[
          const SizedBox(height: 14),
          LotusSectionHeader(
            title: isAr ? 'نتائج البحث' : 'Search Results',
          ),
          for (final u in social.searchResults)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      child: Text(
                        u.displayName.isNotEmpty ? u.displayName[0].toUpperCase() : 'P',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Elo ${u.onlineElo} • ${_presenceLabel(u.presence, isAr)}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    if (u.relation == 'friend')
                      FilledButton.tonal(
                        onPressed: u.presence == 'online'
                            ? () => _challengePlayer(u)
                            : null,
                        child: Text(isAr ? 'تحدي' : 'Challenge'),
                      )
                    else if (u.relation == 'outgoing_pending')
                      Chip(label: Text(isAr ? 'بانتظار القبول' : 'Pending'))
                    else
                      FilledButton.icon(
                        onPressed: () {
                          appHaptic(ref, AppHapticKind.light);
                          ctrl.sendFriendRequest(u.userId);
                        },
                        icon: const Icon(Icons.person_add_rounded, size: 16),
                        label: Text(isAr ? 'إضافة' : 'Add'),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (social.incomingRequests.isNotEmpty) ...[
          const SizedBox(height: 14),
          LotusSectionHeader(
            title: isAr ? 'طلبات صداقة واردة' : 'Incoming Requests',
          ),
          for (final req in social.incomingRequests)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            req.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text('Elo ${req.onlineElo}', style: TextStyle(fontSize: 12, color: muted)),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          ctrl.respondFriendRequest(req.userId, accept: false),
                      child: Text(isAr ? 'رفض' : 'Decline'),
                    ),
                    FilledButton(
                      onPressed: () {
                        appHaptic(ref, AppHapticKind.light);
                        ctrl.respondFriendRequest(req.userId, accept: true);
                      },
                      child: Text(isAr ? 'قبول' : 'Accept'),
                    ),
                  ],
                ),
              ),
            ),
        ],
        const FriendPuzzlesSection(),
        if (social.friends.isNotEmpty) ...[
          const SizedBox(height: 14),
          _rivalryHeroCard(
            social.friends.reduce((a, b) => b.h2hGames > a.h2hGames ? b : a),
            isAr,
            muted,
          ),
        ],
        const SizedBox(height: 16),
        LotusSectionHeader(
          title: isAr
              ? 'الأصدقاء (${social.friends.length})'
              : 'Friends (${social.friends.length})',
        ),
        if (social.friends.isEmpty)
          LotusElevatedCard(
            child: Row(
              children: [
                Icon(Icons.people_outline_rounded, color: muted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    isAr
                        ? 'ابحث عن أصدقائك أعلاه لإضافتهم وتحديهم في أي وقت.'
                        : 'Search for players above to add friends and challenge them anytime.',
                    style: TextStyle(color: muted),
                  ),
                ),
              ],
            ),
          )
        else
          for (final f in social.friends)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () => _openRivalry(f, isAr),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _presenceColor(f.presence, muted),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.displayName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Elo ${f.onlineElo} • ${_presenceLabel(f.presence, isAr)}',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                          if (f.h2hGames > 0)
                            Text(
                              isAr
                                  ? 'بينكما: ${f.h2hWins}-${f.h2hDraws}-${f.h2hLosses}'
                                  : 'H2H: ${f.h2hWins}-${f.h2hDraws}-${f.h2hLosses}',
                              style: const TextStyle(fontSize: 12, color: AppColors.lotusOrange),
                            ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: f.presence == 'online'
                          ? () => _challengePlayer(f)
                          : null,
                      icon: const Icon(Icons.sports_esports_rounded, size: 16),
                      label: Text(isAr ? 'تحدي' : 'Challenge'),
                    ),
                    IconButton(
                      tooltip: isAr ? 'المنافسة' : 'Rivalry',
                      onPressed: () => _openRivalry(f, isAr),
                      icon: const Icon(Icons.local_fire_department_rounded, size: 20, color: AppColors.lotusOrange),
                    ),
                    IconButton(
                      tooltip: isAr ? 'إزالة' : 'Remove',
                      onPressed: () => ctrl.removeFriend(f.userId),
                      icon: Icon(Icons.close_rounded, size: 18, color: muted),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildLeaderboardTab(
    BuildContext context,
    SocialState social,
    SocialController ctrl,
    bool isAr,
    Color muted,
  ) {
    final lb = social.leaderboard;
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('leaderboard_tab'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: LeaderboardKind.values.map((k) {
            return ChoiceChip(
              label: Text(k.label(isAr)),
              selected: social.leaderboardKind == k,
              onSelected: (_) {
                appHaptic(ref);
                ctrl.loadLeaderboard(k);
              },
            );
          }).toList(),
        ),
        if (lb?.myEntry != null) ...[
          const SizedBox(height: 12),
          LotusElevatedCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.workspace_premium_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isAr
                        ? 'ترتيبك الحالي: #${lb!.myEntry!.rank} من ${lb.total}'
                        : 'Your Rank: #${lb!.myEntry!.rank} of ${lb.total}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  '${lb.myEntry!.score}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (lb == null || lb.entries.isEmpty)
          LotusElevatedCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      social.errorMessage != null
                          ? (isAr
                              ? 'تعذّر تحميل المتصدرين بسبب عدم الاتصال بالسيرفر.'
                              : 'Could not load leaderboards while offline.')
                          : (isAr
                              ? 'لا توجد نتائج مصنفة بعد.'
                              : 'No ranked players yet.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                    if (social.errorMessage != null) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: social.isLoading ? null : ctrl.loadAll,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          for (final e in lb.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        '#${e.rank}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: switch (e.rank) {
                            1 => AppColors.amber,
                            2 => AppColors.sky,
                            3 => AppColors.emerald,
                            _ => muted,
                          },
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        e.isMe
                            ? '${e.displayName} (${isAr ? 'أنت' : 'You'})'
                            : e.displayName,
                        style: TextStyle(
                          fontWeight: e.isMe ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${e.score}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildClubsTab(
    BuildContext context,
    SocialState social,
    SocialController ctrl,
    bool isAr,
    Color muted,
  ) {
    final active = social.activeClub;
    if (active != null) {
      return ListView(
        key: const ValueKey('club_detail'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Row(
            children: [
              IconButton(
                onPressed: ctrl.clearActiveClub,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: Text(
                  active.summary.name,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
              ),
              if (active.summary.isMember)
                OutlinedButton(
                  onPressed: () => ctrl.leaveClub(active.summary.clubId),
                  child: Text(isAr ? 'مغادرة' : 'Leave'),
                )
              else
                FilledButton(
                  onPressed: () => ctrl.joinClub(active.summary.clubId),
                  child: Text(isAr ? 'انضمام' : 'Join'),
                ),
            ],
          ),
          if (active.summary.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(active.summary.description, style: TextStyle(color: muted)),
          ],
          const SizedBox(height: 14),
          LotusSectionHeader(
            title: isAr
                ? 'الأعضاء (${active.members.length})'
                : 'Members (${active.members.length})',
          ),
          for (final m in active.members.take(15))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: Text('Elo ${m.onlineElo}', style: TextStyle(color: muted)),
            ),
          const SizedBox(height: 12),
          LotusSectionHeader(title: isAr ? 'ساحة النادي' : 'Club Feed'),
          if (active.summary.isMember)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _clubMsgCtrl,
                      decoration: InputDecoration(
                        hintText: isAr ? 'اكتب رسالة للنادي...' : 'Write to the club...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      final txt = _clubMsgCtrl.text.trim();
                      if (txt.isEmpty) return;
                      final ok = await ctrl.postClubMessage(active.summary.clubId, txt);
                      if (!mounted) return;
                      if (ok) _clubMsgCtrl.clear();
                    },
                    child: Text(isAr ? 'إرسال' : 'Send'),
                  ),
                ],
              ),
            ),
          for (final msg in active.messages)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: LotusElevatedCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      msg.displayName,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                    const SizedBox(height: 2),
                    Text(msg.body),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return ListView(
      key: const ValueKey('clubs_list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _openCreateClubDialog(isAr),
            icon: const Icon(Icons.add_rounded),
            label: Text(isAr ? 'إنشاء نادي جديد' : 'Create Club'),
          ),
        ),
        const SizedBox(height: 14),
        if (social.clubs.isEmpty)
          LotusElevatedCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  social.errorMessage != null
                      ? (isAr
                          ? 'تعذّر تحميل الأندية بسبب عدم الاتصال بالسيرفر.'
                          : 'Could not load clubs while offline.')
                      : (isAr
                          ? 'لا توجد أندية عامة بعد — كن أول من ينشئ نادياً!'
                          : 'No clubs yet — be the first to start one!'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
                if (social.errorMessage != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: social.isLoading ? null : ctrl.loadAll,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(isAr ? 'إعادة المحاولة' : 'Retry'),
                  ),
                ],
              ],
            ),
          )
        else
          for (final c in social.clubs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LotusElevatedCard(
                padding: const EdgeInsets.all(14),
                child: InkWell(
                  onTap: () => ctrl.openClub(c.clubId),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            if (c.description.isNotEmpty)
                              Text(
                                c.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: muted),
                              ),
                            const SizedBox(height: 4),
                            Text(
                              isAr ? '${c.memberCount} عضو' : '${c.memberCount} members',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                      if (c.isMember)
                        Chip(label: Text(isAr ? 'عضو' : 'Joined'))
                      else
                        FilledButton.tonal(
                          onPressed: () => ctrl.joinClub(c.clubId),
                          child: Text(isAr ? 'انضمام' : 'Join'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
