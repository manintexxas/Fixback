import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/features/home/presentation/viewmodels/home_viewmodel.dart';

import 'package:user/features/home/domain/datasources/home_fixtures_data_source.dart';
import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/home/domain/repositories/home_repositories_impl.dart';
import 'package:user/features/home/presentation/screens/ticket_detail_screen.dart';
import 'package:user/features/home/presentation/widgets/home_filter_strip.dart';
import 'package:user/features/home/presentation/widgets/home_header.dart';
import 'package:user/features/home/presentation/widgets/location_switcher_sheet.dart';
import 'package:user/features/home/presentation/widgets/ticket_feed.dart';
import 'package:user/features/home/presentation/widgets/ticket_feed_skeleton.dart';

import 'package:user/features/location/domain/model/location_model.dart';
import 'package:user/features/location/location_module.dart';
import 'package:user/features/location/presentation/widgets/resolved_location_sheet.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final HomeViewModel _viewModel;
  late final LocationModule _locationModule;

  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    const dataSource = HomeFixtureDataSource();
    const repository = HomeRepositoryImpl(dataSource);

    _locationModule = LocationModule.create();
    _viewModel = HomeViewModel(repository);
    _viewModel.load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _viewModel.dispose();
    _locationModule.dispose();
    super.dispose();
  }

  void _showNotice(String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _showTicketAction(String action, HomeTicket ticket) {
    _showNotice('$action untuk "${ticket.title}" belum diintegrasikan.');
  }

  void _openTicket(HomeTicket ticket) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    const duration = Duration(milliseconds: 650);

    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        transitionDuration: reduceMotion ? Duration.zero : duration,
        reverseTransitionDuration: reduceMotion ? Duration.zero : duration,
        pageBuilder: (context, animation, secondaryAnimation) {
          return TicketDetailScreen(
            ticket: ticket,
            onContribute: () async {
              _showTicketAction('Kontribusi', ticket);
              return null;
            },
            onShare: () {
              _showTicketAction('Berbagi', ticket);
            },
          );
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final fade = CurvedAnimation(
            parent: animation,
            curve: const Interval(0.16, 1, curve: Curves.easeOutCubic),
            reverseCurve: const Interval(0, 0.84, curve: Curves.easeInCubic),
          );

          return FadeTransition(opacity: fade, child: child);
        },
      ),
    );
  }

  Future<void> _openLocationSwitcher(
    HomeLocationContext locationContext,
  ) async {
    final resolution = await showModalBottomSheet<LocationCodeResolution>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => LocationSwitcherSheet(
        locationContext: locationContext,
        repository: _locationModule.repository,
        onLocationSelected: _viewModel.selectLocation,
      ),
    );

    if (!mounted || resolution == null) return;

    await _confirmResolvedLocation(resolution);
  }

  Future<void> _confirmResolvedLocation(
    LocationCodeResolution resolution,
  ) async {
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      backgroundColor: FixbackColors.surface,
      builder: (_) => ResolvedLocationSheet(resolution: resolution),
    );

    if (!mounted || confirmed != true) return;

    _viewModel.selectLocation(
      HomeLocation(
        id: resolution.locationId,
        name: resolution.locationName,
        areaLabel: resolution.accessPointName,
      ),
    );

    _showNotice('Lokasi berhasil dipilih. Kehadiran belum diverifikasi.');
  }

  String get _emptyDescription {
    if (_viewModel.statusFilter != TicketStatusFilter.all) {
      return 'Tidak ada laporan yang cocok dengan pilihan status ini.';
    }

    if (_viewModel.sortOrder == TicketSortOrder.longestWaiting) {
      return 'Belum ada laporan aktif yang sedang menunggu.';
    }

    return 'Belum ada laporan untuk lokasi ini.';
  }

  Future<void> _refreshHome() async {
    await _viewModel.load();

    if (!mounted) return;

    if (_viewModel.errorMessage != null && _viewModel.feed != null) {
      _showNotice('Pembaruan gagal. Data terakhir tetap ditampilkan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) {
        final location = _viewModel.locationContext;
        final feed = _viewModel.feed;
        final hasData = feed != null;

        final hasStatusFilter =
            _viewModel.statusFilter != TicketStatusFilter.all;

        return ColoredBox(
          color: FixbackColors.background,
          child: RefreshIndicator(
            onRefresh: _refreshHome,
            color: FixbackColors.primary,
            backgroundColor: FixbackColors.surface,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverAppBar(
                  primary: true,
                  pinned: true,
                  floating: false,
                  automaticallyImplyLeading: false,
                  centerTitle: false,
                  toolbarHeight: 72,
                  titleSpacing: FixbackSizes.pagePadding,
                  backgroundColor: FixbackColors.primary,
                  foregroundColor: FixbackColors.onPrimary,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  bottom: const PreferredSize(
                    preferredSize: Size.fromHeight(1),
                    child: ColoredBox(
                      color: Color(0x24FFFFFF),
                      child: SizedBox(height: 1, width: double.infinity),
                    ),
                  ),
                  title: location != null
                      ? HomeHeader(
                          locationContext: location,
                          onLocationTap: () {
                            _openLocationSwitcher(location);
                          },
                        )
                      : _HomeHeaderPlaceholder(loading: _viewModel.isLoading),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      FixbackSizes.pagePadding,
                      FixbackSizes.space3,
                      FixbackSizes.pagePadding,
                      FixbackSizes.space3,
                    ),
                    child: HomeFilterStrip(
                      statusFilter: _viewModel.statusFilter,
                      sortOrder: _viewModel.sortOrder,
                      onStatusChanged: _viewModel.setStatusFilter,
                      onSortChanged: _viewModel.setSortOrder,
                    ),
                  ),
                ),
                if (!hasData && _viewModel.isLoading)
                  const TicketFeedSkeleton()
                else if (!hasData && _viewModel.errorMessage != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _HomeStateMessage(
                      icon: Icons.cloud_off_outlined,
                      title: 'Belum dapat memuat laporan',
                      description: _viewModel.errorMessage!,
                      actionLabel: 'Coba lagi',
                      onAction: _viewModel.load,
                    ),
                  )
                else if (_viewModel.visibleTickets.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _HomeStateMessage(
                      icon: Icons.inbox_outlined,
                      title: 'Belum ada laporan',
                      description: _emptyDescription,
                      actionLabel: hasStatusFilter
                          ? 'Reset ke Semua Status'
                          : null,
                      onAction: hasStatusFilter
                          ? _viewModel.resetStatusFilter
                          : null,
                    ),
                  )
                else
                  TicketFeed(
                    tickets: _viewModel.visibleTickets,
                    onOpen: _openTicket,
                    onShare: (ticket) {
                      _showTicketAction('Berbagi', ticket);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HomeHeaderPlaceholder extends StatelessWidget {
  const _HomeHeaderPlaceholder({required this.loading});

  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(
          Icons.location_on_rounded,
          color: FixbackColors.onPrimary,
          size: FixbackSizes.iconMedium,
        ),
        const SizedBox(width: FixbackSizes.space2),
        Expanded(
          child: Text(
            loading ? 'Memuat lokasi...' : 'Lokasi tidak tersedia',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: FixbackTypography.labelLargeStyle.copyWith(
              color: FixbackColors.onPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _HomeStateMessage extends StatelessWidget {
  const _HomeStateMessage({
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: FixbackColors.textSecondary),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: FixbackSizes.space2),
            Text(
              description,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: FixbackColors.textSecondary,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: FixbackSizes.space4),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
