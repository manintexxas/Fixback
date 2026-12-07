import 'package:flutter/foundation.dart';

import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/home/domain/repositories/home_repository.dart';

class HomeViewModel extends ChangeNotifier {
  HomeViewModel(this._repository);

  final HomeRepository _repository;

  HomeLocationContext? _locationContext;
  HomeFeed? _feed;

  bool _isLoading = false;
  bool _disposed = false;
  String? _errorMessage;

  TicketStatusFilter _statusFilter = TicketStatusFilter.all;
  TicketSortOrder _sortOrder = TicketSortOrder.latest;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  HomeLocationContext? get locationContext => _locationContext;
  HomeFeed? get feed => _feed;

  TicketStatusFilter get statusFilter => _statusFilter;
  TicketSortOrder get sortOrder => _sortOrder;

  List<HomeTicket> get visibleTickets {
    final filtered = (_feed?.tickets ?? const <HomeTicket>[])
        .where(_matchesFilters)
        .toList();

    switch (_sortOrder) {
      case TicketSortOrder.latest:
        filtered.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      case TicketSortOrder.popular:
        filtered.sort(
          (a, b) => b.contributorCount.compareTo(a.contributorCount),
        );

      case TicketSortOrder.longestWaiting:
        filtered.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }

    return List.unmodifiable(filtered);
  }

  bool _matchesFilters(HomeTicket ticket) {
    if (_sortOrder == TicketSortOrder.longestWaiting &&
        ticket.status == TicketStatus.resolved) {
      return false;
    }

    return switch (_statusFilter) {
      TicketStatusFilter.all => true,
      TicketStatusFilter.processing => ticket.status == TicketStatus.processing,
      TicketStatusFilter.underRepair =>
        ticket.status == TicketStatus.underRepair,
      TicketStatusFilter.resolved => ticket.status == TicketStatus.resolved,
    };
  }

  Future<void> load() async {
    if (_isLoading || _disposed) return;

    _isLoading = true;
    _errorMessage = null;
    _notify();

    try {
      final results = await Future.wait<Object>([
        _repository.fetchLocationContext(),
        _repository.fetchHomeFeed(),
      ]);

      _locationContext = results[0] as HomeLocationContext;
      _feed = results[1] as HomeFeed;
    } catch (_) {
      _errorMessage = 'Data belum berhasil dimuat. Silakan coba lagi.';
    } finally {
      _isLoading = false;
      _notify();
    }
  }

  void setStatusFilter(TicketStatusFilter filter) {
    if (_statusFilter == filter) return;

    _statusFilter = filter;
    _notify();
  }

  void setSortOrder(TicketSortOrder order) {
    if (_sortOrder == order) return;

    _sortOrder = order;
    _notify();
  }

  void resetStatusFilter() {
    setStatusFilter(TicketStatusFilter.all);
  }

  void selectLocation(HomeLocation location) {
    if (_disposed || _locationContext == null) return;

    final currentContext = _locationContext!;

    final recentLocations = [
      RecentLocation(location: location, lastVisitedAt: DateTime.now().toUtc()),
      ...currentContext.recentLocations.where(
        (item) => item.location.id != location.id,
      ),
    ];

    _locationContext = HomeLocationContext(
      selectedLocation: location,
      presence: LocationPresence.unknown,
      recentLocations: recentLocations,
    );

    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
