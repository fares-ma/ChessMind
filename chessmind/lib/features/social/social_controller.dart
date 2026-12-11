import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/chessmind_api_client.dart';
import 'friend_play_controller.dart';

enum LeaderboardKind {
  onlineElo('online_elo', 'تقييم الأونلاين', 'Online Elo'),
  puzzleElo('puzzle_elo', 'تقييم الألغاز', 'Puzzle Elo'),
  xp('xp', 'نقاط الخبرة (XP)', 'Total XP'),
  weeklyWins('weekly_wins', 'فوز الأسبوع', 'Weekly Wins');

  const LeaderboardKind(this.slug, this.labelAr, this.labelEn);
  final String slug;
  final String labelAr;
  final String labelEn;
  String label(bool isAr) => isAr ? labelAr : labelEn;
}

class SocialState {
  const SocialState({
    this.isLoading = false,
    this.errorMessage,
    this.friends = const [],
    this.incomingRequests = const [],
    this.outgoingRequests = const [],
    this.searchResults = const [],
    this.searchQuery = '',
    this.leaderboardKind = LeaderboardKind.onlineElo,
    this.leaderboard,
    this.clubs = const [],
    this.activeClub,
    this.myUserId,
  });

  final bool isLoading;
  final String? errorMessage;
  final List<ApiSocialPlayer> friends;
  final List<ApiSocialPlayer> incomingRequests;
  final List<ApiSocialPlayer> outgoingRequests;
  final List<ApiSocialPlayer> searchResults;
  final String searchQuery;
  final LeaderboardKind leaderboardKind;
  final ApiLeaderboardResponse? leaderboard;
  final List<ApiClubSummary> clubs;
  final ApiClubDetail? activeClub;

  /// The viewer's own player id — shown so a friend can add them by id
  /// (guest accounts have no searchable display name).
  final String? myUserId;

  SocialState copyWith({
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    List<ApiSocialPlayer>? friends,
    List<ApiSocialPlayer>? incomingRequests,
    List<ApiSocialPlayer>? outgoingRequests,
    List<ApiSocialPlayer>? searchResults,
    String? searchQuery,
    LeaderboardKind? leaderboardKind,
    ApiLeaderboardResponse? leaderboard,
    List<ApiClubSummary>? clubs,
    ApiClubDetail? activeClub,
    bool clearActiveClub = false,
    String? myUserId,
  }) => SocialState(
    isLoading: isLoading ?? this.isLoading,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    friends: friends ?? this.friends,
    incomingRequests: incomingRequests ?? this.incomingRequests,
    outgoingRequests: outgoingRequests ?? this.outgoingRequests,
    searchResults: searchResults ?? this.searchResults,
    searchQuery: searchQuery ?? this.searchQuery,
    leaderboardKind: leaderboardKind ?? this.leaderboardKind,
    leaderboard: leaderboard ?? this.leaderboard,
    clubs: clubs ?? this.clubs,
    activeClub: clearActiveClub ? null : (activeClub ?? this.activeClub),
    myUserId: myUserId ?? this.myUserId,
  );
}

class SocialController extends Notifier<SocialState> {
  bool _disposed = false;
  int _searchToken = 0;
  int _leaderboardToken = 0;

  @override
  SocialState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    return const SocialState();
  }

  Future<void> loadAll() async {
    final api = ref.read(chessMindApiClientProvider);
    if (!api.isConfigured) {
      state = state.copyWith(
        errorMessage: 'Server not configured.',
        isLoading: false,
      );
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    await Future.wait([
      refreshFriends(),
      loadLeaderboard(state.leaderboardKind),
      loadClubs(),
      _loadMyUserId(),
      ref.read(friendPlayProvider.notifier).refreshPuzzles(),
    ]);
    if (!_disposed) {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> _loadMyUserId() async {
    if (state.myUserId != null) return;
    final res = await ref.read(chessMindApiClientProvider).getMe();
    if (_disposed) return;
    final id = res.data?.userId;
    if (res.success && id != null && id.isNotEmpty) {
      state = state.copyWith(myUserId: id);
    }
  }

  Future<void> refreshFriends() async {
    final res = await ref.read(chessMindApiClientProvider).getSocialFriends();
    if (_disposed) return;
    if (res.success && res.data != null) {
      state = state.copyWith(
        friends: res.data!.friends,
        incomingRequests: res.data!.incomingRequests,
        outgoingRequests: res.data!.outgoingRequests,
      );
    } else if (res.error != null) {
      state = state.copyWith(errorMessage: res.error!.message);
    }
  }

  Future<void> searchUsers(String query) async {
    final token = ++_searchToken;
    final trimmed = query.trim();
    state = state.copyWith(searchQuery: trimmed, clearError: true);
    if (trimmed.isEmpty) {
      state = state.copyWith(searchResults: const []);
      return;
    }
    final res = await ref.read(chessMindApiClientProvider).searchSocialUsers(trimmed);
    if (_disposed || token != _searchToken) return;
    if (res.success && res.data != null) {
      state = state.copyWith(searchResults: res.data);
    } else if (res.error != null) {
      state = state.copyWith(errorMessage: res.error!.message);
    }
  }

  Future<bool> sendFriendRequest(String toUserId) async {
    final res = await ref.read(chessMindApiClientProvider).sendFriendRequest(toUserId);
    if (_disposed) return false;
    if (!res.success) {
      state = state.copyWith(errorMessage: res.error?.message ?? 'Request failed.');
      return false;
    }
    await refreshFriends();
    if (state.searchQuery.isNotEmpty) {
      await searchUsers(state.searchQuery);
    }
    return true;
  }

  Future<void> respondFriendRequest(String requesterId, {required bool accept}) async {
    final res = await ref
        .read(chessMindApiClientProvider)
        .respondFriendRequest(requesterId, accept: accept);
    if (_disposed) return;
    if (!res.success) {
      state = state.copyWith(errorMessage: res.error?.message);
      return;
    }
    await refreshFriends();
  }

  Future<void> removeFriend(String friendUserId) async {
    await ref.read(chessMindApiClientProvider).removeFriend(friendUserId);
    if (!_disposed) {
      await refreshFriends();
    }
  }

  Future<void> loadLeaderboard(LeaderboardKind kind) async {
    final token = ++_leaderboardToken;
    state = state.copyWith(leaderboardKind: kind, clearError: true);
    final res = await ref.read(chessMindApiClientProvider).getLeaderboard(kind.slug);
    if (_disposed || token != _leaderboardToken) return;
    if (res.success && res.data != null) {
      state = state.copyWith(leaderboard: res.data);
    } else if (res.error != null) {
      state = state.copyWith(errorMessage: res.error!.message);
    }
  }

  Future<void> loadClubs({String? query}) async {
    final res = await ref.read(chessMindApiClientProvider).listClubs(query: query);
    if (_disposed) return;
    if (res.success && res.data != null) {
      state = state.copyWith(clubs: res.data);
    } else if (res.error != null) {
      state = state.copyWith(errorMessage: res.error!.message);
    }
  }

  Future<ApiClubDetail?> createClub({
    required String name,
    String description = '',
    String badgeColor = 'blue',
  }) async {
    final res = await ref.read(chessMindApiClientProvider).createClub(
          name: name,
          description: description,
          badgeColor: badgeColor,
        );
    if (_disposed) return null;
    if (!res.success || res.data == null) {
      state = state.copyWith(errorMessage: res.error?.message ?? 'Could not create club.');
      return null;
    }
    state = state.copyWith(activeClub: res.data);
    await loadClubs();
    return res.data;
  }

  Future<void> openClub(String clubId) async {
    final res = await ref.read(chessMindApiClientProvider).getClubDetail(clubId);
    if (_disposed) return;
    if (res.success && res.data != null) {
      state = state.copyWith(activeClub: res.data);
    }
  }

  Future<void> joinClub(String clubId) async {
    final res = await ref.read(chessMindApiClientProvider).joinClub(clubId);
    if (_disposed) return;
    if (res.success && res.data != null) {
      state = state.copyWith(activeClub: res.data);
      await loadClubs();
    }
  }

  Future<void> leaveClub(String clubId) async {
    await ref.read(chessMindApiClientProvider).leaveClub(clubId);
    if (_disposed) return;
    state = state.copyWith(clearActiveClub: true);
    await loadClubs();
  }

  Future<bool> postClubMessage(String clubId, String body) async {
    final res = await ref.read(chessMindApiClientProvider).postClubMessage(clubId, body);
    if (_disposed) return false;
    if (!res.success) {
      state = state.copyWith(errorMessage: res.error?.message);
      return false;
    }
    await openClub(clubId);
    return true;
  }

  /// Friends Rivalry with [friendUserId]; null (and an error banner) on failure.
  Future<ApiRivalry?> loadRivalry(String friendUserId) async {
    final res = await ref.read(chessMindApiClientProvider).getRivalry(friendUserId);
    if (_disposed) return null;
    if (!res.success || res.data == null) {
      state = state.copyWith(errorMessage: res.error?.message ?? 'Could not load rivalry.');
      return null;
    }
    return res.data;
  }

  void clearActiveClub() {
    state = state.copyWith(clearActiveClub: true);
  }
}

final socialControllerProvider = NotifierProvider<SocialController, SocialState>(
  SocialController.new,
);
